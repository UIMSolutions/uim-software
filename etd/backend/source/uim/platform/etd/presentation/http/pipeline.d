/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.presentation.http.pipeline;

import std.algorithm.searching : canFind, startsWith;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.string : strip, toLower;
import vibe.core.log : logError;
import vibe.data.json : Json, JSONException;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, HTTPStatus;
import uim.platform.etd.domain;
import uim.platform.etd.infrastructure.container : Container;
import uim.platform.etd.ports.services : AuditEvent;
import uim.platform.etd.presentation.http.security;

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

/// "application/json" and "application/<x>+json", with or without parameters.
bool isJsonContentType(string contentType) {
    import std.algorithm.searching : endsWith;
    import std.string : indexOf;
    auto semi = contentType.indexOf(';');
    auto type = (semi < 0 ? contentType : contentType[0 .. semi]).strip.toLower;
    return type == "application/json" || (type.startsWith("application/") && type.endsWith("+json"));
}

unittest {
    assert(isJsonContentType("application/json; charset=utf-8") && isJsonContentType("application/merge-patch+json"));
    assert(!isJsonContentType("text/plain") && !isJsonContentType(""));
}

alias ApiHandler = void delegate(ref ApiContext ctx) @safe;

/// The API pipeline: security headers, CORS, language negotiation, rate limits, JWT authentication,
/// localized error mapping and request metrics around every API handler.
class ApiPipeline {
    private Container c;

    this(Container container) {
        this.c = container;
    }

    /// Public endpoint (no token required, principal filled if a valid token is present).
    HTTPServerRequestDelegate open(ApiHandler handler) {
        return wrap(handler, Access(false, true, false));
    }

    /// Endpoint that requires a valid bearer token.
    HTTPServerRequestDelegate secured(ApiHandler handler) {
        return wrap(handler, Access(true, false, false));
    }

    /// Own session: also available while the user still has to change an initial password.
    HTTPServerRequestDelegate session(ApiHandler handler) {
        return wrap(handler, Access(true, true, false));
    }

    /// Endpoint that checks a password: strict rate limit per client address.
    HTTPServerRequestDelegate credentials(ApiHandler handler, bool requireAuth) {
        return wrap(handler, Access(requireAuth, true, true));
    }

    /// CORS preflight for all API routes.
    void preflight(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(req, res);
        res.statusCode = HTTPStatus.noContent;
        res.writeVoidBody();
    }

    private struct Access {
        bool requireAuth;
        bool beforePasswordChange;
        bool checksPassword;
    }

    private HTTPServerRequestDelegate wrap(ApiHandler handler, Access access) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto sw = StopWatch(AutoStart.yes);
            ApiContext ctx;
            ctx.req = req;
            ctx.res = res;
            ctx.language = negotiateLanguage(req);
            applyHeaders(req, res);
            try {
                admit(ctx, access);
                requireJsonBody(req);
                handler(ctx);
            } catch (EtdException e) {
                writeProblem(ctx, e);
            } catch (JSONException e) {
                writeProblem(ctx, new EtdException(ErrorKind.validation, "error.badRequest", [e.msg]));
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                writeMessage(ctx, 500, "internal", "error.internal");
            }
            c.metrics.record(req.requestPath.toString, res.statusCode, sw.peek.total!"usecs");
        };
    }

    /// Authentication and rate limits. Signed-in callers count per user, all others per client address.
    private void admit(ref ApiContext ctx, Access access) {
        const server = c.config.server;
        auto client = clientKey(server, ctx.req);
        if (access.checksPassword)
            limit("credentials:" ~ client, server.loginsPerMinute);

        auto token = bearerToken(ctx.req);
        if (token.length) {
            try ctx.principal = c.authentication.authenticate(token);
            catch (AuthenticationException e) {
                limit("address:" ~ client, server.requestsPerMinute);
                throw e;
            }
            limit("user:" ~ ctx.principal.tenantId ~ ":" ~ ctx.principal.userId, server.requestsPerMinute);
        } else {
            limit("address:" ~ client, server.requestsPerMinute);
            if (access.requireAuth) throw new AuthenticationException();
        }
        if (ctx.principal.mustChangePassword && !access.beforePasswordChange)
            throw new PasswordChangeRequiredException();
    }

    private void limit(string key, size_t perMinute) {
        long retryAfter;
        if (!c.limiter.tryAcquire(key, perMinute, retryAfter))
            throw new TooManyRequestsException(retryAfter);
    }

    /// A body in another format would be ignored silently; it is refused instead. This also rules out
    /// cross-site form posts, which cannot send application/json.
    private static void requireJsonBody(HTTPServerRequest req) {
        immutable hasBody = req.headers.get("Content-Length", "0") != "0" || "Transfer-Encoding" in req.headers;
        if (hasBody && !isJsonContentType(req.contentType))
            throw new EtdException(ErrorKind.unsupportedMediaType, "error.unsupportedMediaType");
    }

    private string negotiateLanguage(HTTPServerRequest req) {
        auto explicit = req.query.get("sap-language", req.query.get("lang", req.headers.get("X-Language", "")));
        return c.messages.negotiate(explicit.length ? explicit : req.headers.get("Accept-Language", "en"));
    }

    private void applyHeaders(HTTPServerRequest req, HTTPServerResponse res) {
        applySecurityHeaders(c.config.server, req, res, apiContentPolicy);
        res.headers["Cache-Control"] = "no-store";
        res.headers["Vary"] = "Origin, Accept-Language";
        auto origin = req.headers.get("Origin", "");
        if (origin.length && (c.config.server.corsOrigins.canFind(origin) || c.config.server.corsOrigins.canFind("*"))) {
            res.headers["Access-Control-Allow-Origin"] = origin;
            res.headers["Access-Control-Expose-Headers"] = "Location, Retry-After";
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
    private void writeProblem(ref ApiContext ctx, EtdException e) {
        int status;
        final switch (e.kind) {
        case ErrorKind.validation: status = 400; break;
        case ErrorKind.unauthenticated: status = 401; break;
        case ErrorKind.forbidden: status = 403; break;
        case ErrorKind.notFound: status = 404; break;
        case ErrorKind.conflict: status = 409; break;
        case ErrorKind.locked: status = 423; break;
        case ErrorKind.unavailable: status = 503; break;
        case ErrorKind.tooManyRequests: status = 429; break;
        case ErrorKind.unsupportedMediaType: status = 415; break;
        }
        if (status == 401)
            ctx.res.headers["WWW-Authenticate"] = `Bearer realm="etd"`;
        if (auto limited = cast(TooManyRequestsException) e)
            ctx.res.headers["Retry-After"] = limited.retryAfterSeconds.to!string;
        if (status == 403)
            c.audit.record(AuditEvent(c.clock.nowIso(), ctx.principal.tenantId, ctx.principal.username, "access.denied",
                ctx.req.method.to!string ~ " " ~ ctx.req.requestPath.toString, false, e.args.length ? e.args[0] : ""));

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
