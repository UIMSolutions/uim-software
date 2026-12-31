/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.http.pipeline;

import std.algorithm.searching : canFind, startsWith;
import std.conv : to;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.array : split;
import std.format : format;
import std.string : strip;
import vibe.core.log : logError;
import vibe.data.json : Json, JSONException;
import vibe.http.status : HTTPStatus;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.container : Container;
import uim.platform.ewm.ports.services : AuditEvent;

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

/// Address of the client without its port, as the key of rate limits. X-Forwarded-For counts only when a proxy is
/// configured as trusted, and then only the last entry: the one that proxy added itself. Everything before it can
/// be forged by the client.
string clientAddress(Container c, HTTPServerRequest req) {
    if (c.config.server.trustProxy) {
        auto hops = req.headers.get("X-Forwarded-For", "").split(",");
        if (hops.length && hops[$ - 1].strip.length)
            return networkOf(hops[$ - 1].strip);
    }
    return networkOf(req.peer);
}

/// "192.0.2.1:5000" → "192.0.2.1"; IPv6 addresses → their /64 network, because one client can use all of it.
string networkOf(string address) {
    import std.socket : Internet6Address, SocketException;
    import std.string : indexOf, lastIndexOf;

    auto host = address;
    if (host.startsWith("[")) {
        immutable end = host.indexOf(']');
        host = end > 0 ? host[1 .. end] : host[1 .. $];
    } else if (host.canFind('.') && host.canFind(':')) {
        immutable port = host.lastIndexOf(':');
        if (!host[port .. $].canFind('.')) host = host[0 .. port];
        if (host.startsWith("::ffff:")) host = host[7 .. $];
    }
    if (!host.canFind(':')) return host;
    try {
        auto network = Internet6Address.parse(host)[0 .. 8];
        return (() @trusted => format("%(%02x%)::/64", network))();
    } catch (SocketException) {
        return host;
    }
}

unittest {
    assert(networkOf("192.0.2.1:5000") == "192.0.2.1" && networkOf("192.0.2.1") == "192.0.2.1");
    assert(networkOf("::ffff:192.0.2.1") == "192.0.2.1" && networkOf("::ffff:192.0.2.1:80") == "192.0.2.1");
    assert(networkOf("[2001:db8::1]:5000") == networkOf("2001:db8::2"));
    assert(networkOf("2001:db8::1") != networkOf("2001:db8:0:1::1"));
    assert(networkOf("unknown") == "unknown");
}

/// Headers every response carries, whichever adapter sends it.
void applySecurityHeaders(Container c, HTTPServerResponse res) {
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["X-Frame-Options"] = "SAMEORIGIN";
    res.headers["Referrer-Policy"] = "same-origin";
    res.headers["Cross-Origin-Opener-Policy"] = "same-origin";
    res.headers["Permissions-Policy"] = "camera=(), geolocation=(), microphone=()";
    if (c.config.server.https)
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
        return wrap(handler, Access.anyone);
    }

    /// Endpoint that requires a valid bearer token.
    HTTPServerRequestDelegate secured(ApiHandler handler) {
        return wrap(handler, Access.user);
    }

    /// Like secured, but also open to users who still have to change their password.
    HTTPServerRequestDelegate account(ApiHandler handler) {
        return wrap(handler, Access.pendingUser);
    }

    private enum Access { anyone, pendingUser, user }

    /// CORS preflight for all API routes.
    void preflight(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(req, res);
        res.statusCode = HTTPStatus.noContent;
        res.writeVoidBody();
    }

    private HTTPServerRequestDelegate wrap(ApiHandler handler, Access access) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto sw = StopWatch(AutoStart.yes);
            ApiContext ctx;
            ctx.req = req;
            ctx.res = res;
            ctx.language = requestLanguage(req);
            applyHeaders(req, res);
            try {
                auto token = bearerToken(req);
                if (token.length) {
                    ctx.principal = authenticate(req, token);
                    throttle("user:" ~ ctx.principal.userId);
                } else {
                    throttle("address:" ~ clientAddress(c, req));
                    if (access != Access.anyone)
                        throw new AuthenticationException();
                }
                if (access == Access.user && ctx.principal.mustChangePassword)
                    throw new EwmException(ErrorKind.forbidden, "error.passwordChangeRequired");
                handler(ctx);
            } catch (EwmException e) {
                if (e.kind == ErrorKind.forbidden)
                    c.audit.record(AuditEvent(c.clock.nowIso(), ctx.principal.tenantId, ctx.principal.username,
                        "api.denied", req.method.to!string ~ " " ~ req.requestPath.toString, false, e.messageKey));
                writeProblem(ctx, e);
            } catch (JSONException e) {
                writeProblem(ctx, new EwmException(ErrorKind.validation, "error.badRequest", [e.msg]));
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                writeMessage(ctx, 500, "internal", "error.internal");
            }
            c.metrics.record(req.requestPath.toString, res.statusCode, sw.peek.total!"usecs");
        };
    }

    private Principal authenticate(HTTPServerRequest req, string token) {
        try return c.authentication.authenticate(token);
        catch (AuthenticationException e) {
            throttle("address:" ~ clientAddress(c, req));
            throw e;
        }
    }

    private void throttle(string key) {
        immutable wait = c.apiLimiter.retryAfter(key);
        if (wait > 0) throw new RateLimitException(wait);
        c.apiLimiter.hit(key);
    }

    private static string requestLanguage(HTTPServerRequest req) {
        auto explicit = req.query.get("sap-language", req.query.get("lang", req.headers.get("X-Language", "")));
        return negotiateLanguage(explicit.length ? explicit : req.headers.get("Accept-Language", "en"));
    }

    private void applyHeaders(HTTPServerRequest req, HTTPServerResponse res) {
        applySecurityHeaders(c, res);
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
    private void writeProblem(ref ApiContext ctx, EwmException e) {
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
            ctx.res.headers["WWW-Authenticate"] = `Bearer realm="ewm"`;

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
