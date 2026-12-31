module uim.platform.cve.presentation.rest.pipeline;

import std.algorithm.searching : startsWith;
import std.conv : to;
import std.string : strip, toLower;
import vibe.core.log : logError;
import vibe.data.json : Json, JSONException;
import vibe.http.common : HTTPStatusException;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.configuration : languageTag;
import uim.platform.cve.presentation.http.guard;
import uim.platform.cve.presentation.http.services;

@safe:

/// Everything an API handler needs of the current request.
struct ApiContext {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string language;
    bool https;

    string id() { return req.params.get("id", ""); }
    string query(string name) { return req.query.get(name, ""); }

    /// JSON object of the body. Only application/json is accepted: a foreign website cannot send that type
    /// without a CORS preflight, which this API never grants.
    Json content() {
        if (!req.contentType.toLower.startsWith("application/json") || req.json.type != Json.Type.object)
            throw new CveException(ErrorKind.validation, "errorRequest");
        return req.json;
    }

    string text(string key) {
        auto p = key in content;
        if (p is null || p.type != Json.Type.string) throw invalid(FieldError(key, "errorRequired"));
        return p.get!string;
    }

    /// The version the client has read (optimistic locking).
    long expectedVersion() {
        auto p = "version" in content;
        if (p is null || p.type != Json.Type.int_) throw invalid(FieldError("version", "errorRequired"));
        return p.get!long;
    }

    void send(Json body_, int status = 200) { res.writeJsonBody(body_, status); }

    void done() {
        res.statusCode = 204;
        res.writeVoidBody();
    }
}

alias ApiHandler = void delegate(ref ApiContext) @safe;

/// Who may call a route.
enum Access {
    open,              /// everyone
    signedIn,          /// also with an expired initial password (own account only)
    full               /// signed in, initial password changed; the use case checks the scope
}

/// Wraps every API handler: headers, rate limit, authentication and localized errors.
class ApiPipeline {
    private Services c;
    private Guard guard;

    this(Services c, Guard guard) {
        this.c = c;
        this.guard = guard;
    }

    HTTPServerRequestDelegate handle(Access access, ApiHandler handler, bool isLogin = false) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto ctx = ApiContext(req, res);
            ctx.https = guard.isHttps(req);
            auto wanted = req.query.get("lang", "");
            ctx.language = c.messages.negotiate(wanted.length ? wanted : req.headers.get("Accept-Language", ""));
            securityHeaders(res, ctx.https);
            res.headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'";
            res.headers["Cache-Control"] = "no-store";
            res.headers["Content-Language"] = languageTag(ctx.language);
            res.headers["Vary"] = "Accept-Language";
            try {
                guard.admit(req, isLogin);
                if (access != Access.open) {
                    auto header = req.headers.get("Authorization", "");
                    if (!header.toLower.startsWith("bearer ")) throw unauthenticated();
                    ctx.principal = c.cases.authentication.authenticate(header[7 .. $].strip);
                    if (access == Access.full && ctx.principal.mustChangePassword)
                        throw new CveException(ErrorKind.forbidden, "errorChangePassword");
                }
                handler(ctx);
            } catch (CveException e) {
                if (e.kind == ErrorKind.unavailable) logError("%s", e.msg);
                fail(ctx, statusOf(e.kind), e.kind.to!string, e.messageKey, e.fields);
            } catch (JSONException) {
                fail(ctx, 400, "validation", "errorRequest");
            } catch (HTTPStatusException e) {
                fail(ctx, e.status, "request", "errorRequest");
            } catch (Exception e) {
                // Details go to the log only, never to the client.
                logError("%s %s: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                fail(ctx, 500, "internal", "errorInternal");
            }
        };
    }

    private void fail(ref ApiContext ctx, int status, string code, string key, const FieldError[] fields = null) {
        if (ctx.res.headerWritten) return;
        if (status == 401) ctx.res.headers["WWW-Authenticate"] = `Bearer realm="cve"`;
        if (status == 429) ctx.res.headers["Retry-After"] = "60";
        auto details = Json.emptyArray;
        foreach (f; fields)
            details ~= Json(["field": Json(f.field), "messageKey": Json(f.messageKey),
                "message": Json(c.messages.text(ctx.language, f.messageKey))]);
        ctx.send(Json(["error": Json(["code": Json(code), "messageKey": Json(key),
            "message": Json(c.messages.text(ctx.language, key)), "details": details])]), status);
    }
}
