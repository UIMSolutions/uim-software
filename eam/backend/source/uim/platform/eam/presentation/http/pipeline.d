/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.http.pipeline;

import std.algorithm.searching : canFind, endsWith, startsWith;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.string : strip, toLower;
import vibe.core.log : logError;
import vibe.data.json : Json, JSONException;
import vibe.http.common : HTTPMethod;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, HTTPStatus;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.container : Container;
import uim.platform.eam.presentation.http.security;

@safe:

/// Request context handed to API handlers.
struct ApiContext {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string language;

    /// JSON body (empty object if none). Malformed JSON → 400.
    Json body_() {
        auto j = req.json;
        return j.type == Json.Type.undefined ? Json.emptyObject : j;
    }

    string param(string name) {
        return req.params.get(name, "");
    }

    string query(string name, string fallback = "") {
        return req.query.get(name, fallback);
    }

    void send(Json value, int status = 200) {
        res.writeJsonBody(value, status);
    }

    void noContent() {
        res.statusCode = HTTPStatus.noContent;
        res.writeVoidBody();
    }
}

alias ApiHandler = void delegate(ref ApiContext ctx) @safe;

/// The API pipeline: security headers, CORS, language negotiation, JWT authentication, rate limit per user,
/// localized error mapping and request metrics around every API handler.
class ApiPipeline {
    private Container c;

    this(Container container) {
        this.c = container;
    }

    /// Public endpoint (no token required, principal filled if a valid token is present).
    HTTPServerRequestDelegate open(ApiHandler handler) {
        return wrap(handler, false);
    }

    /// Endpoint that requires a valid bearer token.
    HTTPServerRequestDelegate secured(ApiHandler handler) {
        return wrap(handler, true);
    }

    /// CORS preflight for all API routes.
    void preflight(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(req, res);
        res.statusCode = HTTPStatus.noContent;
        res.writeVoidBody();
    }

    private HTTPServerRequestDelegate wrap(ApiHandler handler, bool requireAuth) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto sw = StopWatch(AutoStart.yes);
            ApiContext ctx;
            ctx.req = req;
            ctx.res = res;
            ctx.language = negotiateLanguage(req);
            applyHeaders(req, res);
            try {
                auto token = bearerToken(req);
                if (token.length)
                    ctx.principal = c.authentication.authenticate(token);
                else if (requireAuth)
                    throw new AuthenticationException();
                if (ctx.principal.authenticated) {
                    immutable wait = c.apiLimiter.acquire(ctx.principal.tenantId ~ "/" ~ ctx.principal.userId);
                    if (wait > 0) throw new RateLimitException(wait);
                }
                if (hasForeignBody(req))
                    writeMessage(ctx, 415, "unsupportedMediaType", "error.unsupportedMediaType");
                else
                    handler(ctx);
            } catch (EamException e) {
                writeProblem(ctx, e);
            } catch (JSONException e) {
                writeProblem(ctx, new EamException(ErrorKind.validation, "error.badRequest", [e.msg]));
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                writeMessage(ctx, 500, "internal", "error.internal");
            }
            c.metrics.record(req.requestPath.toString, res.statusCode, sw.peek.total!"usecs");
        };
    }

    /// True for a request body that is not declared as JSON (it would otherwise be ignored silently).
    private static bool hasForeignBody(HTTPServerRequest req) {
        if (req.method == HTTPMethod.GET || req.method == HTTPMethod.HEAD) return false;
        immutable hasBody = req.headers.get("Content-Length", "0") != "0" || "Transfer-Encoding" in req.headers;
        auto type = req.contentType.toLower;
        return hasBody && type != "application/json" && !type.endsWith("+json");
    }

    private string negotiateLanguage(HTTPServerRequest req) {
        auto explicit = req.query.get("sap-language", req.query.get("lang", req.headers.get("X-Language", "")));
        return c.messages.negotiate(explicit.length ? explicit : req.headers.get("Accept-Language", "en"));
    }

    private void applyHeaders(HTTPServerRequest req, HTTPServerResponse res) {
        applySecurityHeaders(res, c.config.server);
        res.headers["Cache-Control"] = "no-store";
        res.headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'self'";
        auto origin = req.headers.get("Origin", "");
        if (origin.length && (c.config.server.corsOrigins.canFind(origin) || c.config.server.corsOrigins.canFind("*"))) {
            res.headers["Access-Control-Allow-Origin"] = origin;
            res.headers["Vary"] = "Origin";
            res.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type, Accept-Language, X-Language";
            res.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS";
            res.headers["Access-Control-Max-Age"] = "600";
        }
    }

    private static string bearerToken(HTTPServerRequest req) {
        auto auth = req.headers.get("Authorization", "").strip;
        if (auth.length > 7 && (auth.startsWith("Bearer ") || auth.startsWith("bearer ")))
            return auth[7 .. $].strip;
        return "";
    }

    /// Localized error body (OData-like): { "error": { code, message, status, details[] } }.
    private void writeProblem(ref ApiContext ctx, EamException e) {
        int status;
        final switch (e.kind) {
        case ErrorKind.validation: status = 400; break;
        case ErrorKind.unauthenticated: status = 401; break;
        case ErrorKind.forbidden: status = 403; break;
        case ErrorKind.notFound: status = 404; break;
        case ErrorKind.conflict: status = 409; break;
        case ErrorKind.locked: status = 423; break;
        case ErrorKind.rateLimited: status = 429; break;
        case ErrorKind.unavailable: status = 503; break;
        }
        if (auto limited = cast(RateLimitException) e)
            ctx.res.headers["Retry-After"] = limited.retryAfterSeconds.to!string;
        if (status == 401)
            ctx.res.headers["WWW-Authenticate"] = `Bearer realm="eam"`;

        auto err = Json.emptyObject;
        err["code"] = e.kind.to!string;
        err["messageKey"] = e.messageKey;
        err["message"] = c.messages.text(ctx.language, e.messageKey, e.args);
        err["status"] = status;
        auto details = Json.emptyArray;
        foreach (f; e.fieldErrors) {
            auto d = Json.emptyObject;
            d["field"] = f.field;
            d["messageKey"] = f.messageKey;
            d["message"] = c.messages.text(ctx.language, f.messageKey, f.args);
            details ~= d;
        }
        err["details"] = details;
        ctx.send(Json(["error": err]), status);
    }

    private void writeMessage(ref ApiContext ctx, int status, string code, string key) {
        auto err = Json.emptyObject;
        err["code"] = code;
        err["messageKey"] = key;
        err["message"] = c.messages.text(ctx.language, key);
        err["status"] = status;
        err["details"] = Json.emptyArray;
        ctx.send(Json(["error": err]), status);
    }
}
