/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.presentation.web.session;

import std.variant : Variant;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerSettings, SessionOption;
import vibe.http.session : Session, SessionStorageType, SessionStore;
import uim.platform.ps.domain;
import uim.platform.ps.infrastructure.container : Container;
import uim.platform.ps.infrastructure.security : randomHex;
import uim.platform.ps.ports : IClock;
import uim.platform.ps.presentation.http.pipeline : authenticateToken, bearerToken;

@safe:

enum sessionCookie = "ps.session";

/// Enables server-side sessions for the web interface. The cookie is HttpOnly and SameSite=Strict (vibe.d default);
/// the JWT never reaches the browser. Behind a TLS proxy the service sees plain HTTP, so the Secure attribute is
/// set by configuration (server.secureCookies).
void configureWebSessions(HTTPServerSettings settings, IClock clock, bool secureCookies) {
    settings.sessionStore = new ExpiringSessionStore(clock);
    settings.sessionIdCookie = sessionCookie;
    settings.sessionOptions = secureCookies ? SessionOption.httpOnly | SessionOption.secure : SessionOption.httpOnly;
}

/// Sessions in memory that end after a time without requests: eight hours when signed in, half an hour for
/// sessions that only carry the CSRF token and the language of the sign-in page.
final class ExpiringSessionStore : SessionStore {
    enum long idleSeconds = 8 * 3600;
    enum long anonymousSeconds = 30 * 60;
    /// Session key that marks a signed-in user.
    enum signedInKey = "signedIn";

    private struct Entry {
        Variant[string] values;
        long lastUse;
    }

    private Entry[string] entries;
    private IClock clock;
    private long nextPurge;

    this(IClock clock) {
        this.clock = clock;
    }

    @property SessionStorageType storageType() const {
        return SessionStorageType.native;
    }

    @property size_t length() const {
        return entries.length;
    }

    Session create() {
        purge();
        auto s = createSessionInstance();
        entries[s.id] = Entry(null, clock.nowUnix());
        return s;
    }

    Session open(string id) {
        auto e = id in entries;
        if (e is null) return Session.init;
        immutable now = clock.nowUnix();
        if (expired(*e, now)) {
            entries.remove(id);
            return Session.init;
        }
        e.lastUse = now;
        return createSessionInstance(id);
    }

    void set(string id, string name, Variant value) @trusted {
        // Nothing is stored in a session that a parallel request has ended.
        if (auto e = id in entries) e.values[name] = value;
    }

    Variant get(string id, string name, lazy Variant defaultVal) @trusted {
        if (auto e = id in entries)
            if (auto v = name in e.values) return *v;
        return defaultVal;
    }

    bool isKeySet(string id, string key) {
        auto e = id in entries;
        return e !is null && (key in e.values) !is null;
    }

    void remove(string id, string key) {
        if (auto e = id in entries) e.values.remove(key);
    }

    void destroy(string id) {
        entries.remove(id);
    }

    int iterateSession(string id, scope int delegate(string key) @safe del) {
        if (auto e = id in entries)
            foreach (key; e.values.keys)
                if (auto ret = del(key)) return ret;
        return 0;
    }

    private static bool expired(const ref Entry e, long now) {
        return now - e.lastUse > ((signedInKey in e.values) !is null ? idleSeconds : anonymousSeconds);
    }

    /// Removes expired sessions, at most once a minute.
    private void purge() {
        immutable now = clock.nowUnix();
        if (now < nextPurge) return;
        nextPurge = now + 60;
        foreach (id; entries.keys)
            if (expired(entries[id], now)) entries.remove(id);
    }
}

/// Session access of the web interface: JWT, CSRF token, language, theme and a one-shot message.
struct WebSessions {
    private Container c;

    /// Tokens closer than this to their expiry are renewed with the next request.
    enum refreshWindowSeconds = 10 * 60;

    this(Container container) {
        this.c = container;
    }

    /// Principal of the signed-in user, or Principal.init.
    ///
    /// Local mode: the JWT is in the session and is renewed shortly before it expires. XSUAA mode: the approuter
    /// sends the JWT with every request; the session holds only the CSRF token, language and theme.
    /// Throws AuthenticationException when the token is no longer valid.
    Principal principal(HTTPServerRequest req, HTTPServerResponse res) {
        if (!c.tokens.canIssue) {
            auto forwarded = bearerToken(req);
            if (!forwarded.length) return Principal.init;
            auto external = authenticateToken(c, forwarded);
            ensureCsrf(req, res);
            req.session.set(ExpiringSessionStore.signedInKey, true);
            return external;
        }
        auto token = storedToken(req);
        if (!token.length) return Principal.init;
        Principal p;
        try
            p = authenticateToken(c, token);
        catch (AuthenticationException e) {
            // A parallel request may have renewed the token in the meantime, which revokes the old one.
            auto current = storedToken(req);
            if (!current.length || current == token) throw e;
            p = authenticateToken(c, current);
        }
        if (p.expiresAt - c.clock.nowUnix() < refreshWindowSeconds) {
            auto renewed = c.authentication.refresh(p);
            renew(req, renewed.token.token);
            p = renewed.principal;
        }
        return p;
    }

    private static string storedToken(HTTPServerRequest req) {
        return req.session ? req.session.get!string("token", "") : "";
    }

    /// Starts a fresh session after sign-in (a new id: no session fixation).
    void begin(HTTPServerRequest req, HTTPServerResponse res, string token, string language) {
        end(req, res);
        req.session = res.startSession();
        req.session.set(ExpiringSessionStore.signedInKey, true);
        req.session.set("token", token);
        req.session.set("csrf", randomHex(32));
        setLanguage(req, language);
    }

    void end(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session) return;
        res.terminateSession();
        req.session = Session.init;
    }

    /// Replaces the token of the session.
    void renew(HTTPServerRequest req, string token) {
        if (req.session) req.session.set("token", token);
    }

    /// CSRF token of the session; starts an anonymous session when there is none.
    string ensureCsrf(HTTPServerRequest req, HTTPServerResponse res) {
        if (!req.session) req.session = res.startSession();
        string token = req.session.get!string("csrf", "");
        if (!token.length) {
            token = randomHex(32);
            req.session.set("csrf", token);
        }
        return token;
    }

    /// True if the form field _csrf or the header X-CSRF-Token carries the token of the session.
    bool checkCsrf(HTTPServerRequest req) {
        auto expected = req.session ? req.session.get!string("csrf", "") : "";
        auto actual = req.form.get("_csrf", req.headers.get("X-CSRF-Token", ""));
        if (!expected.length || actual.length != expected.length) return false;
        ubyte diff;
        foreach (i; 0 .. expected.length) diff |= expected[i] ^ actual[i];
        return diff == 0;
    }

    /// Language chosen in this session ("" = none).
    string chosenLanguage(HTTPServerRequest req) {
        return req.session ? req.session.get!string("lang", "") : "";
    }

    /// Language of the page: the choice of the session, then the browser (Accept-Language), then English.
    string language(HTTPServerRequest req) {
        auto chosen = chosenLanguage(req);
        return chosen.length ? chosen : c.messages.negotiate(req.headers.get("Accept-Language", "en"));
    }

    /// Stores a language; an empty one clears the choice, unsupported ones are ignored.
    void setLanguage(HTTPServerRequest req, string language) {
        if (!req.session) return;
        if (!language.length) req.session.remove("lang");
        else if (supported(language)) req.session.set("lang", language);
    }

    /// Language of the URL parameters lang or sap-language ("" = none or not supported).
    string requestedLanguage(HTTPServerRequest req) {
        import std.string : toLower;
        auto value = req.query.get("lang", req.query.get("sap-language", "")).toLower;
        return supported(value) ? value : "";
    }

    private bool supported(string language) {
        import std.algorithm.searching : canFind;
        return c.messages.languages.canFind(language);
    }

    /// "light", "dark" or "auto" (follows the operating system).
    string theme(HTTPServerRequest req) {
        return req.session ? req.session.get!string("theme", "auto") : "auto";
    }

    void setTheme(HTTPServerRequest req, string theme) {
        if (req.session && (theme == "light" || theme == "dark" || theme == "auto"))
            req.session.set("theme", theme);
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
        if (!type.length) return;
        text = req.session.get!string("flashText", "");
        req.session.remove("flashType");
        req.session.remove("flashText");
    }
}

unittest {
    static class FixedClock : IClock {
        long now = 1_000_000;
        long nowUnix() { return now; }
        string nowIso() { return iso(now); }
        string iso(long unix) { return ""; }
    }
    auto clock = new FixedClock;
    auto store = new ExpiringSessionStore(clock);
    auto visitor = store.create();
    auto user = store.create();
    user.set(ExpiringSessionStore.signedInKey, true);
    user.set("token", "t");
    assert(store.open(user.id).get!string("token", "") == "t" && !store.open("unknown"));

    clock.now += ExpiringSessionStore.anonymousSeconds + 1;
    assert(!store.open(visitor.id) && store.open(user.id));         // opening counts as use
    clock.now += ExpiringSessionStore.idleSeconds;
    assert(store.open(user.id));
    clock.now += ExpiringSessionStore.idleSeconds + 1;
    auto fresh = store.create();                                     // purges
    assert(store.length == 1 && !store.open(user.id));
    store.destroy(fresh.id);
    fresh.set("late", "x");                                          // ended by a parallel request
    assert(fresh.get!string("late", "") == "" && store.length == 0);
}
