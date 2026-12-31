module uim.platform.cve.presentation.web.pipeline;

import core.time : seconds;
import std.algorithm.searching : startsWith;
import std.string : indexOf;
import vibe.core.log : logError;
import vibe.http.common : Cookie, HTTPMethod, HTTPStatusException;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.cve.application.dtos : Login;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.configuration : languageTag, supportedLanguages;
import uim.platform.cve.presentation.http.guard;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.web.models;

@safe:

/// Everything comes from this server; no inline scripts or styles.
enum pagePolicy = "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; "
    ~ "form-action 'self'; frame-ancestors 'none'";

private enum sessionCookie = "cve_web";
private enum languageCookie = "cve_language";

struct WebContext {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string userLanguage;       /// from the profile
    bool https;
    Page page;

    string id() { return req.params.get("id", ""); }
    string query(string name) { return req.query.get(name, ""); }

    /// htmx wants the part of the page that changed. Going back in the browser history needs the full page.
    bool partial() {
        return isHtmx(req) && req.headers.get("HX-History-Restore-Request", "") != "true";
    }

    /// Leaves the page after a change.
    void redirect(string href) {
        res.headers["HX-Redirect"] = href;
        res.statusCode = 200;
        res.writeBody("", "text/html; charset=utf-8");
    }

    void refresh() {
        res.headers["HX-Refresh"] = "true";
        res.writeBody("", "text/html; charset=utf-8");
    }

    string session() { return req.cookies.get(sessionCookie, ""); }

    void startSession(Login l, long now) { setCookie(sessionCookie, l.refreshToken, l.expiresAt - now); }
    void endSession() { setCookie(sessionCookie, "", 0); }
    void setLanguage(string language) { setCookie(languageCookie, language, 365 * 86_400); }

    private void setCookie(string name, string value, long maxAge) {
        auto cookie = new Cookie;
        cookie.value = value;
        cookie.path = "/";
        cookie.httpOnly = true;
        cookie.secure = https;
        cookie.sameSite = Cookie.SameSite.lax;     // links from other sites work; changes need the HX-Request header
        cookie.maxAge = maxAge.seconds;
        res.cookies[name] = cookie;
    }
}

alias WebHandler = void delegate(ref WebContext) @safe;

enum WebAccess {
    open,              /// everyone
    signedIn,          /// also with an initial password that must be changed
    full
}

bool isHtmx(HTTPServerRequest req) { return req.headers.get("HX-Request", "") == "true"; }

/// Wraps every page: headers, rate limit, session, language and localized errors.
class WebPipeline {
    private Services s;
    private Guard guard;

    this(Services s, Guard guard) {
        this.s = s;
        this.guard = guard;
    }

    HTTPServerRequestDelegate handle(WebAccess access, WebHandler handler, bool isLogin = false) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            auto ctx = WebContext(req, res);
            ctx.https = guard.isHttps(req);
            securityHeaders(res, ctx.https);
            res.headers["Content-Security-Policy"] = pagePolicy;
            res.headers["Cache-Control"] = "no-store";
            ctx.page.messages = s.messages;
            ctx.page.language = languageOf(ctx);
            try {
                guard.admit(req, isLogin);
                // The header forces a CORS preflight, which other sites do not pass.
                if (req.method != HTTPMethod.GET && req.method != HTTPMethod.HEAD && !isHtmx(req)) throw forbidden();
                if (access != WebAccess.open) {
                    ctx.principal = s.cases.authentication.resume(ctx.session);
                    ctx.userLanguage = s.cases.authentication.profile(ctx.principal).language;
                    ctx.page.language = languageOf(ctx);
                    if (access == WebAccess.full && ctx.principal.mustChangePassword) {
                        if (isHtmx(req)) ctx.redirect("/password");
                        else res.redirect("/password");
                        return;
                    }
                    frame(ctx);
                }
                res.headers["Content-Language"] = languageTag(ctx.page.language);
                handler(ctx);
            } catch (CveException e) {
                if (e.kind == ErrorKind.unavailable) logError("%s", e.msg);
                if (e.kind == ErrorKind.unauthenticated) signIn(ctx);
                else fail(ctx, statusOf(e.kind), e.messageKey);
            } catch (HTTPStatusException e) {
                fail(ctx, e.status, "errorRequest");
            } catch (Exception e) {
                // Details go to the log only.
                logError("%s %s: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                fail(ctx, 500, "errorInternal");
            }
        };
    }

    /// Own setting, then the choice on this device, then the browser.
    private string languageOf(ref WebContext ctx) {
        import std.algorithm.searching : canFind;
        if (ctx.userLanguage.length) return ctx.userLanguage;
        auto chosen = ctx.req.cookies.get(languageCookie, "");
        return supportedLanguages.canFind(chosen) ? chosen
            : s.messages.negotiate(ctx.req.headers.get("Accept-Language", ""));
    }

    private void frame(ref WebContext ctx) {
        auto p = ctx.principal;
        ctx.page.userName = p.displayName;
        ctx.page.userRole = ctx.page.role(s.cases.authentication.profile(p).role);
        void item(bool visible, string href, string icon, string key) {
            immutable path = ctx.req.requestPath.toString;
            if (visible) ctx.page.nav ~= NavItem(href, icon, ctx.page.t(key),
                path == href || (href != "/" && path.startsWith(href ~ "/")));
        }
        immutable read = p.has(Scope.Display);
        item(read, "/", "home", "navOverview");
        item(read, "/vulnerabilities", "alert-triangle", "navVulnerabilities");
        item(read, "/findings", "checklist", "navFindings");
        item(read, "/assets", "server", "navAssets");
        item(p.has(Scope.Users), "/users", "users", "navUsers");
        item(p.has(Scope.Roles) || p.has(Scope.Users), "/roles", "shield-lock", "navRoles");
        item(p.has(Scope.Audit), "/audit", "history", "navAudit");
        immutable done = ctx.query("done");
        if (done == "saved" || done == "deleted") ctx.page.notice = ctx.page.t(done);
    }

    private void signIn(ref WebContext ctx) {
        ctx.endSession();
        if (isHtmx(ctx.req)) return ctx.redirect("/login");
        ctx.res.redirect("/login?next=" ~ urlEncode(ctx.req.requestURI));
    }

    private void fail(ref WebContext ctx, int status, string key) {
        if (ctx.res.headerWritten) return;
        ctx.res.statusCode = status;
        if (status == 429) ctx.res.headers["Retry-After"] = "60";
        auto page = ctx.page;
        string text = page.t(key);
        if (isHtmx(ctx.req)) {
            ctx.res.headers["HX-Retarget"] = "#message";
            ctx.res.headers["HX-Reswap"] = "innerHTML";
            ctx.res.headers["HX-Push-Url"] = "false";
            () @trusted { ctx.res.render!("message.dt", page, text); }();
        } else {
            page.title = text;
            () @trusted { ctx.res.render!("error.dt", page, text); }();
        }
    }
}

/// Only paths of this site: a link to the sign-in page must not lead elsewhere afterwards.
string safePath(string next) {
    if (!next.length || next[0] != '/' || next.startsWith("//") || next.indexOf('\\') >= 0) return "/";
    foreach (c; next) if (c < ' ') return "/";
    return next;
}

unittest {
    assert(safePath("/findings?status=open") == "/findings?status=open");
    foreach (bad; ["", "//evil", "https://evil", "/\\evil", "/\t/evil"]) assert(safePath(bad) == "/", bad);
}
