/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.web.session;

import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerSettings, SessionOption;
import vibe.http.session : MemorySessionStore;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.container : Container;
import uim.platform.asset_strategy_performance.infrastructure.security : randomHex;
import uim.platform.asset_strategy_performance.presentation.http.pipeline : authenticateToken;

@safe:

/// Enables server-side sessions for the web UI. The session cookie is HttpOnly and SameSite=Strict
/// (vibe.d default); the JWT itself never reaches the browser.
void configureWebSessions(HTTPServerSettings settings) {
    settings.sessionStore = new MemorySessionStore;
    settings.sessionIdCookie = "asp.session";
    settings.sessionOptions = SessionOption.httpOnly;
}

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
    void begin(HTTPServerRequest req, HTTPServerResponse res, string token, string language) {
        if (req.session)
            res.terminateSession();
        req.session = res.startSession();
        req.session.set("token", token);
        req.session.set("csrf", randomHex(32));
        if (language.length)
            req.session.set("lang", c.messages.negotiate(language));
    }

    /// Switches the language of the session (user menu); unsupported languages are ignored.
    /// An empty language clears the choice (the browser language applies again).
    void setLanguage(HTTPServerRequest req, string language) {
        if (!req.session) return;
        if (!language.length)
            req.session.remove("lang");
        else if (c.messages.negotiate(language) == language)
            req.session.set("lang", language);
    }

    /// Color theme of the session: "light", "dark" or "auto" (follows the operating system).
    string theme(HTTPServerRequest req) {
        return req.session ? req.session.get!string("theme", "auto") : "auto";
    }

    void setTheme(HTTPServerRequest req, string theme) {
        if (req.session && (theme == "light" || theme == "dark" || theme == "auto"))
            req.session.set("theme", theme);
    }

    void end(HTTPServerRequest req, HTTPServerResponse res) {
        if (req.session)
            res.terminateSession();
    }

    /// Replaces the token of the session (e.g. after a profile change, so that the new display name shows).
    void renew(HTTPServerRequest req, string token) {
        if (req.session) req.session.set("token", token);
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

    /// True if the submitted form carries the session's CSRF token.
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

    /// Language: session choice, then the browser's Accept-Language.
    string language(HTTPServerRequest req) {
        if (req.session) {
            auto lang = req.session.get!string("lang", "");
            if (lang.length) return lang;
        }
        return c.messages.negotiate(req.headers.get("Accept-Language", "en"));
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
