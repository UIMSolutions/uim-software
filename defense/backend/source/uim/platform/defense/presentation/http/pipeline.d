/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.http.pipeline;

import std.algorithm.searching : canFind, startsWith;
import std.array : join;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.string : strip;
import vibe.core.log : logError;
import vibe.data.json : Json, JSONException;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, HTTPStatus;
import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.container : Container;
import uim.platform.defense.ports.services : AuditEvent;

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

/// Verifies a JWT and returns its principal (shared by the REST API and the web UI).
/// Throws AuthenticationException when the token is invalid, expired or revoked.
Principal authenticateToken(Container c, string token) {
    return c.authentication.authenticate(token);
}

/// Address of the client; behind a trusted proxy the entry that proxy appended to X-Forwarded-For.
string clientAddress(Container c, HTTPServerRequest req) {
    import std.string : lastIndexOf;
    if (c.config.server.trustProxy) {
        auto forwarded = req.headers.get("X-Forwarded-For", "");
        auto last = forwarded[forwarded.lastIndexOf(',') + 1 .. $].strip;
        if (last.length) return last;
    }
    return req.clientAddress.toAddressString();
}

/// Counts a sign-in or password attempt. Throws RateLimitException when the client has to wait.
void limitLogin(Container c, HTTPServerRequest req) {
    if (auto wait = c.loginLimiter.hit(clientAddress(c, req)))
        throw new RateLimitException(wait);
}

/// HSTS: browsers that reached the service over HTTPS never fall back to HTTP.
void applyTransportSecurity(Container c, HTTPServerResponse res) {
    if (c.config.server.secure)
        res.headers["Strict-Transport-Security"] = "max-age=31536000";
}

/// The API pipeline: security headers, CORS, language negotiation, JWT authentication,
/// localized error mapping and request metrics around every API handler.
class ApiPipeline {
    private Container c;

    this(Container container) {
        this.c = container;
    }

    /// Public endpoint (no token required, principal filled if a valid token is present).
    HTTPServerRequestDelegate open(ApiHandler handler) {
        return wrap(handler, false, true);
    }

    /// Endpoint that requires a valid bearer token.
    HTTPServerRequestDelegate secured(ApiHandler handler) {
        return wrap(handler, true, false);
    }

    /// Like secured, but also available while the user still has to replace an initial password.
    HTTPServerRequestDelegate session(ApiHandler handler) {
        return wrap(handler, true, true);
    }

    /// CORS preflight for all API routes.
    void preflight(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(req, res);
        res.statusCode = HTTPStatus.noContent;
        res.writeVoidBody();
    }

    private HTTPServerRequestDelegate wrap(ApiHandler handler, bool requireAuth, bool allowInitialPassword) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto sw = StopWatch(AutoStart.yes);
            ApiContext ctx;
            ctx.req = req;
            ctx.res = res;
            ctx.language = negotiateLanguage(req);
            applyHeaders(req, res);
            try {
                auto token = bearerToken(req);
                AuthenticationException rejected;
                if (token.length) {
                    try ctx.principal = authenticateToken(c, token);
                    catch (AuthenticationException e) rejected = e;
                } else if (requireAuth) {
                    rejected = new AuthenticationException();
                }
                // Counted before the rejection is reported, so guessing tokens is limited as well.
                limitRequests(ctx);
                if (rejected !is null) throw rejected;
                if (ctx.principal.mustChangePassword && !allowInitialPassword)
                    throw new PasswordChangeRequiredException();
                handler(ctx);
            } catch (AccessDeniedException e) {
                c.audit.record(AuditEvent(c.clock.nowIso(), ctx.principal.tenantId, ctx.principal.username,
                    "api.denied", req.method.to!string ~ " " ~ req.requestPath.toString, false, "scope " ~ e.args.join(",")));
                writeProblem(ctx, e);
            } catch (DefenseException e) {
                writeProblem(ctx, e);
            } catch (JSONException e) {
                writeProblem(ctx, new DefenseException(ErrorKind.validation, "error.badRequest", [e.msg]));
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                writeMessage(ctx, 500, "internal", "error.internal");
            }
            c.metrics.record(req.requestPath.toString, res.statusCode, sw.peek.total!"usecs");
        };
    }

    private void limitRequests(ref ApiContext ctx) {
        auto key = ctx.principal.authenticated ? "user:" ~ ctx.principal.userId : "addr:" ~ clientAddress(c, ctx.req);
        if (auto wait = c.requestLimiter.hit(key))
            throw new RateLimitException(wait);
    }

    private string negotiateLanguage(HTTPServerRequest req) {
        auto explicit = req.query.get("sap-language", req.query.get("lang", req.headers.get("X-Language", "")));
        return c.messages.negotiate(explicit.length ? explicit : req.headers.get("Accept-Language", "en"));
    }

    private void applyHeaders(HTTPServerRequest req, HTTPServerResponse res) {
        applyTransportSecurity(c, res);
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "SAMEORIGIN";
        res.headers["Referrer-Policy"] = "same-origin";
        res.headers["Cache-Control"] = "no-store";
        res.headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'self'";
        auto origin = req.headers.get("Origin", "");
        if (origin.length && (c.config.server.corsOrigins.canFind(origin) || c.config.server.corsOrigins.canFind("*"))) {
            res.headers["Access-Control-Allow-Origin"] = origin;
            res.headers["Vary"] = "Origin";
            res.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type, Accept-Language, X-Language";
            res.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS";
            res.headers["Access-Control-Expose-Headers"] = "Location, Retry-After";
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
    private void writeProblem(ref ApiContext ctx, DefenseException e) {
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
        if (status == 401)
            ctx.res.headers["WWW-Authenticate"] = `Bearer realm="defense"`;

        if (auto limited = cast(RateLimitException) e)
            ctx.res.headers["Retry-After"] = limited.retryAfter.to!string;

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
