/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.web.session;

import std.algorithm.searching : canFind;
import vibe.http.common : Cookie;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerSettings, SessionOption;
import vibe.http.session : MemorySessionStore;
import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.container : Container;
import uim.platform.defense.infrastructure.security : randomHex;
import uim.platform.defense.presentation.http.pipeline : authenticateToken;

@safe:

/// Enables server-side sessions for the web UI. The session cookie is HttpOnly and SameSite=Strict
/// (vibe.d default); the JWT itself never reaches the browser.
/// With `secure` the browser sends it over HTTPS only.
void configureWebSessions(HTTPServerSettings settings, bool secure = false) {
    settings.sessionStore = new MemorySessionStore;
    settings.sessionIdCookie = "defense.session";
    settings.sessionOptions = secure ? SessionOption.httpOnly | SessionOption.secure : SessionOption.httpOnly;
}

/// Cookie that remembers the chosen UI language across sessions (also before sign-in).
enum languageCookie = "ui.lang";

/// Session access of the web UI: JWT, CSRF token, preferred language and a one-shot flash message.
struct WebSessions {
    private Container c;

    /// Tokens closer than this to expiry are renewed on the next request.
    enum refreshWindowSeconds = 10 * 60;

    this(Container container) {
        this.c = container;
    }

    /// Principal of the signed-in user, or Principal.init. Renews the token shortly before it expires.
    /// Throws AuthenticationException when the stored token is no longer valid.
    Principal principal(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session)
            return Principal.init;
        auto token = req.session.get!string("token", "");
        if (!token.length)
            return Principal.init;
        auto p = authenticateToken(c, token);
        if (c.tokens.canIssue && p.expiresAt - c.clock.nowUnix() < refreshWindowSeconds) {
            auto renewed = c.authentication.refresh(p);
            req.session.set("token", renewed.token.token);
            p = renewed.principal;
        }
        return p;
    }

    /// Starts a fresh session after a successful login (new id: no session fixation).
    /// The UI keeps the language the sign-in page was shown in (choice cookie, then browser language);
    /// the language stored for the user only applies when the browser sends none.
    void begin(HTTPServerRequest req, HTTPServerResponse res, string token, string userLanguage) {
        immutable browserLanguage = req.headers.get("Accept-Language", "").length > 0;
        if (req.session)
            res.terminateSession();
        req.session = res.startSession();
        req.session.set("token", token);
        req.session.set("csrf", randomHex(32));
        if (!chosenLanguage(req).length && !browserLanguage && userLanguage.length)
            req.session.set("lang", c.messages.negotiate(userLanguage));
    }

    /// Continues the session with a new token (after a password change ended all sessions of the user).
    void renew(HTTPServerRequest req, string token) {
        req.session.set("token", token);
    }

    void end(HTTPServerRequest req, HTTPServerResponse res) {
        if (req.session)
            res.terminateSession();
    }

    /// CSRF token of the current session ("" without a session).
    string csrf(HTTPServerRequest req) {
        return req.session ? req.session.get!string("csrf", "") : "";
    }

    /// CSRF token for the login form; starts an anonymous session when needed.
    string ensureCsrf(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session)
            req.session = res.startSession();
        string token = req.session.get!string("csrf", "");
        if (!token.length) {
            token = randomHex(32);
            req.session.set("csrf", token);
        }
        return token;
    }

    /// True if the submitted form carries the session's CSRF token (constant-time comparison).
    bool checkCsrf(HTTPServerRequest req) {
        auto expected = csrf(req);
        auto actual = req.form.get("_csrf", req.headers.get("X-CSRF-Token", ""));
        if (!expected.length || actual.length != expected.length)
            return false;
        ubyte diff;
        foreach (i; 0 .. expected.length)
            diff |= expected[i] ^ actual[i];
        return diff == 0;
    }

    /// Language: session choice, then the language cookie, then the browser's Accept-Language.
    string language(HTTPServerRequest req) {
        if (req.session) {
            auto lang = req.session.get!string("lang", "");
            if (lang.length) return lang;
        }
        auto chosen = chosenLanguage(req);
        return chosen.length ? chosen : c.messages.negotiate(req.headers.get("Accept-Language", "en"));
    }

    /// Switches the language of the current session and remembers it in a cookie for a year.
    /// Unsupported codes are ignored.
    void setLanguage(HTTPServerRequest req, HTTPServerResponse res, string code) {
        if (!c.messages.languages.canFind(code))
            return;
        if (req.session)
            req.session.set("lang", code);
        auto cookie = res.setCookie(languageCookie, code, "/ui");
        cookie.maxAge = 365 * 24 * 60 * 60;
        cookie.httpOnly = true;
        cookie.secure = c.config.server.secure;
        cookie.sameSite = Cookie.SameSite.lax;
    }

    private string chosenLanguage(HTTPServerRequest req) {
        auto code = req.cookies.get(languageCookie, "");
        return c.messages.languages.canFind(code) ? code : "";
    }

    /// Message shown once on the next page (post/redirect/get).
    void flash(HTTPServerRequest req, string type, string text) {
        if (!req.session) return;
        req.session.set("flashType", type);
        req.session.set("flashText", text);
    }

    void takeFlash(HTTPServerRequest req, out string type, out string text) {
        if (!req.session) return;
        type = req.session.get!string("flashType", "");
        text = req.session.get!string("flashText", "");
        if (type.length) {
            req.session.remove("flashType");
            req.session.remove("flashText");
        }
    }
}
