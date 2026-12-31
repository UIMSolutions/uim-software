module uim.platform.cve.infrastructure.security.token_service;

import std.string : startsWith;
import vibe.data.json : Json;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.security.jwt;
import uim.platform.cve.ports.services;

@safe:

/// Short-lived HS256 access tokens of the built-in user management. They only identify user and session:
/// permissions are read from the user record with every request.
class LocalTokenService : ITokenService {
    private string secret, issuer, audience;
    private long ttl;
    private IClock clock;

    this(string secret, string issuer, string audience, long ttlSeconds, IClock clock) {
        this.secret = secret;
        this.issuer = issuer;
        this.audience = audience;
        this.ttl = ttlSeconds;
        this.clock = clock;
    }

    bool canIssue() { return true; }
    long ttlSeconds() { return ttl; }

    string issue(const Principal p) {
        immutable now = clock.now;
        return signHS256(Json([
            "iss": Json(issuer), "aud": Json(audience), "sub": Json(p.userId), "sid": Json(p.sessionId),
            "iat": Json(now), "nbf": Json(now), "exp": Json(now + ttl)
        ]), secret);
    }

    Principal verify(string token) {
        try {
            auto claims = verifyHS256(token, secret).claims;
            checkClaims(claims, clock.now, issuer, audience, 0);
            Principal p;
            p.userId = text(claims, "sub");
            p.sessionId = text(claims, "sid");
            return p;
        } catch (JwtException) {
            throw unauthenticated();
        }
    }
}

/// RS256 tokens of SAP XSUAA, forwarded by the approuter. Users and roles are managed in SAP BTP.
class XsuaaTokenService : ITokenService {
    private string xsappname, clientId, verificationKey;
    private IClock clock;

    this(string xsappname, string clientId, string verificationKey, IClock clock) {
        this.xsappname = xsappname;
        this.clientId = clientId;
        this.verificationKey = verificationKey;
        this.clock = clock;
    }

    bool canIssue() { return false; }
    long ttlSeconds() { return 0; }
    string issue(const Principal) { throw unauthenticated(); }

    Principal verify(string token) {
        try {
            auto claims = verifyRS256(token, verificationKey).claims;
            checkClaims(claims, clock.now);
            if (!meantForUs(claims)) throw unauthenticated();
            Principal p;
            p.userId = text(claims, "user_id");
            p.username = text(claims, "user_name");
            p.displayName = p.username;
            if (auto scopes = "scope" in claims)
                if (scopes.type == Json.Type.array)
                    foreach (s; (*scopes).byValue)
                        // "<xsappname>.<Scope>": scopes of other applications are ignored
                        if (s.type == Json.Type.string && s.get!string.startsWith(xsappname ~ "."))
                            p.scopes ~= rightsOf(s.get!string[xsappname.length + 1 .. $]);
            if (!p.userId.length) throw unauthenticated();
            return p;
        } catch (JwtException) {
            throw unauthenticated();
        }
    }

    /// Scopes of approuter/xs-security.json. Users and roles are not managed here, so nobody gets those rights.
    private static Scope[] rightsOf(string name) {
        switch (name) {
        case "Display": return [Scope.Display];
        case "Edit": return [Scope.Vulnerabilities, Scope.Assets, Scope.Findings];
        case "Approve": return [Scope.Approve];
        case "Admin": return [Scope.Audit];
        default: return null;
        }
    }

    /// Audience check: our client id, our application name or one of its scopes.
    private bool meantForUs(Json claims) {
        bool matches(string s) {
            return s.length && (s == clientId || s == xsappname || s.startsWith(xsappname ~ "."));
        }
        if (matches(text(claims, "cid"))) return true;
        if (auto aud = "aud" in claims) {
            if (aud.type == Json.Type.string) return matches(aud.get!string);
            if (aud.type == Json.Type.array)
                foreach (a; (*aud).byValue) if (a.type == Json.Type.string && matches(a.get!string)) return true;
        }
        return false;
    }
}

private string text(Json claims, string key) {
    auto p = key in claims;
    return p !is null && p.type == Json.Type.string ? p.get!string : "";
}

unittest {
    import uim.platform.cve.infrastructure.configuration.clock : SystemClock;

    auto clock = new SystemClock;
    auto service = new LocalTokenService("secret", "iss", "aud", 60, clock);
    Principal p;
    p.userId = "u1";
    p.sessionId = "s1";
    auto token = service.issue(p);
    assert(service.verify(token).sessionId == "s1");

    bool rejects(ITokenService s, string t) {
        try { s.verify(t); return false; } catch (CveException e) return e.kind == ErrorKind.unauthenticated;
    }
    assert(rejects(service, token ~ "x"));
    assert(rejects(new LocalTokenService("secret", "iss", "other", 60, clock), token));
    assert(rejects(service, new LocalTokenService("secret", "iss", "aud", -1, clock).issue(p)));
    // algorithm confusion: an HS256 token must not pass the RS256 service
    assert(rejects(new XsuaaTokenService("cve", "c", "key", clock), token));
}
