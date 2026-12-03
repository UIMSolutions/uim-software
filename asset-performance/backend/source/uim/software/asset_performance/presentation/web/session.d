/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.web.session;

import std.datetime.systime : Clock;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerSettings, SessionOption;
import vibe.http.session : MemorySessionStore;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.infrastructure.security : randomToken;
import uim.software.asset_performance.presentation.web.i18n;

@safe:

/// Enables server-side sessions for the web UI. The session cookie is HttpOnly and SameSite=Lax;
/// the JWT itself stays on the server and never reaches the browser.
void configureWebSessions(HTTPServerSettings settings) {
    settings.sessionStore = new MemorySessionStore;
    settings.sessionIdCookie = "apm.session";
    settings.sessionOptions = SessionOption.httpOnly | SessionOption.noSameSiteStrict;
}

/// Session access of the web UI: JWT, CSRF token, chosen language and a one-shot flash message.
final class WebSessions {
    /// Tokens closer than this to expiry are renewed on the next request (sliding session).
    enum refreshWindowSeconds = 10 * 60;

    private ITokenService tokens;
    private IAuthenticate auth;

    this(ITokenService tokens, IAuthenticate auth) {
        this.tokens = tokens;
        this.auth = auth;
    }

    /// Principal of the signed-in user, or Principal.init when nobody is signed in.
    /// Throws AuthenticationException when the stored token is no longer valid.
    Principal principal(HTTPServerRequest req) {
        if (!req.session) return Principal.init;
        auto token = req.session.get!string("token", "");
        if (!token.length) return Principal.init;
        Principal fromToken;
        string error;
        if (!tokens.verify(token, fromToken, error)) throw new AuthenticationException(error, "Invalid session token");
        // Re-reads the user: deactivation and role changes take effect immediately.
        auto p = auth.principalOf(fromToken);
        if (p.authSource == "local" && req.session.get!long("exp", 0) - now() < refreshWindowSeconds) {
            auto issued = tokens.issue(p);
            req.session.set("token", issued.token);
            req.session.set("exp", issued.expiresAt);
        }
        return p;
    }

    /// Starts a fresh session after a successful sign-in (new id: no session fixation).
    void begin(HTTPServerRequest req, HTTPServerResponse res, string token, long expiresAt, string lang) {
        end(req, res);
        req.session = res.startSession();
        req.session.set("token", token);
        req.session.set("exp", expiresAt);
        req.session.set("csrf", randomToken(32));
        req.session.set("lang", negotiateLanguage(lang));
    }

    void end(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session) return;
        res.terminateSession();
        req.session = typeof(req.session).init;
    }

    /// CSRF token of the session; starts an anonymous session when needed (sign-in form).
    string csrf(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session) req.session = res.startSession();
        string token = req.session.get!string("csrf", "");
        if (!token.length) {
            token = randomToken(32);
            req.session.set("csrf", token);
        }
        return token;
    }

    /// True if the submitted form carries the session's CSRF token (constant-time comparison).
    bool checkCsrf(HTTPServerRequest req) {
        auto expected = req.session ? req.session.get!string("csrf", "") : "";
        auto actual = req.form.get("_csrf", req.headers.get("X-CSRF-Token", ""));
        if (!expected.length || actual.length != expected.length) return false;
        ubyte diff;
        foreach (i; 0 .. expected.length) diff |= expected[i] ^ actual[i];
        return diff == 0;
    }

    /// Language: explicit choice stored in the session, then the browser's Accept-Language.
    string language(HTTPServerRequest req) {
        if (req.session) {
            auto lang = req.session.get!string("lang", "");
            if (lang.length) return lang;
        }
        return negotiateLanguage(req.headers.get("Accept-Language", "en"));
    }

    void setLanguage(HTTPServerRequest req, HTTPServerResponse res, string lang) {
        if (!req.session) req.session = res.startSession();
        req.session.set("lang", negotiateLanguage(lang));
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

    private static long now() {
        return Clock.currTime.toUnixTime;
    }
}
