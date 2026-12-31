/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.security.token_service;

import std.algorithm.searching : canFind, startsWith;
import std.conv : ConvException, to;
import std.string : indexOf;
import vibe.data.json : Json;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.security.jwt;
import uim.platform.ewm.infrastructure.security.random : randomHex;
import uim.platform.ewm.ports.services;

@safe:

/// JWT token service.
/// local: issues and verifies HS256 tokens of the built-in IAM.
/// xsuaa: verifies RS256 tokens issued by SAP XSUAA (forwarded by the approuter); scopes "<xsappname>.<Scope>".
class JwtTokenService : ITokenService {
    private string _mode;
    private string secret;
    private string issuer;
    private string audience;
    private long ttlSeconds;
    private string xsappname;
    private string verificationKey;
    private string clientId;
    private IClock clock;
    private long[string] revoked;   // jti → exp

    static JwtTokenService local(string secret, string issuer, string audience, long ttlMinutes, IClock clock) {
        auto s = new JwtTokenService;
        s._mode = "local";
        s.secret = secret;
        s.issuer = issuer;
        s.audience = audience;
        s.ttlSeconds = ttlMinutes * 60;
        s.clock = clock;
        return s;
    }

    static JwtTokenService xsuaa(string xsappname, string verificationKey, IClock clock,
        string clientId = null) {
        auto s = new JwtTokenService;
        s._mode = "xsuaa";
        s.xsappname = xsappname;
        s.verificationKey = verificationKey;
        s.clientId = clientId;
        s.clock = clock;
        return s;
    }

    string mode() const { return _mode; }

    bool canIssue() const { return _mode == "local"; }

    IssuedToken issue(const ref Principal p) {
        if (!canIssue) throw new AuthenticationException("error.localLoginDisabled");
        immutable now = clock.nowUnix();
        IssuedToken t;
        t.tokenId = randomHex(16);
        t.expiresIn = ttlSeconds;
        t.expiresAt = now + ttlSeconds;

        auto claims = Json.emptyObject;
        claims["iss"] = issuer;
        claims["aud"] = audience;
        claims["sub"] = p.userId;
        claims["iat"] = now;
        claims["nbf"] = now;
        claims["exp"] = t.expiresAt;
        claims["jti"] = t.tokenId;
        claims["user_name"] = p.username;
        claims["name"] = p.displayName;
        claims["zid"] = p.tenantId;
        claims["auth_time"] = p.signedInAt ? p.signedInAt : now;
        claims["ver"] = p.tokenVersion;
        auto roles = Json.emptyArray;
        foreach (r; p.roles) roles ~= Json(r);
        claims["roles"] = roles;
        auto scopes = Json.emptyArray;
        foreach (s; p.scopes) scopes ~= Json(s.to!string);
        claims["scope"] = scopes;
        t.token = signHS256(claims, secret);
        return t;
    }

    Principal verify(string token) {
        DecodedJwt d;
        try {
            d = _mode == "local" ? verifyHS256(token, secret) : verifyRS256(token, verificationKey);
            checkClaims(d.claims, clock.nowUnix(), _mode == "local" ? issuer : null, _mode == "local" ? audience : null);
        } catch (JwtException e) {
            throw new AuthenticationException(e.msg == "token expired" ? "error.tokenExpired" : "error.tokenInvalid");
        }

        auto c = d.claims;
        if (_mode == "xsuaa" && clientId.length && !issuedForThisApp(c))
            throw new AuthenticationException("error.tokenInvalid");
        Principal p;
        p.tokenId = s(c, "jti");
        if (p.tokenId.length && p.tokenId in revoked)
            throw new AuthenticationException("error.tokenRevoked");
        p.expiresAt = c["exp"].get!long;
        p.signedInAt = n(c, "auth_time");
        p.tokenVersion = n(c, "ver");
        p.userId = s(c, "sub").length ? s(c, "sub") : s(c, "user_id");
        p.username = s(c, "user_name");
        p.displayName = s(c, "name");
        if (!p.displayName.length) {
            auto given = s(c, "given_name"), family = s(c, "family_name");
            p.displayName = given.length || family.length ? given ~ " " ~ family : p.username;
        }
        p.tenantId = s(c, "zid").length ? s(c, "zid") : defaultTenant;

        if (auto roles = "roles" in c)
            if (roles.type == Json.Type.array)
                foreach (r; (*roles).byValue) if (r.type == Json.Type.string) p.roles ~= r.get!string;

        if (auto scopes = "scope" in c) {
            if (scopes.type == Json.Type.array) {
                foreach (sc; (*scopes).byValue) {
                    if (sc.type != Json.Type.string) continue;
                    auto name = sc.get!string;
                    if (_mode == "xsuaa") {
                        // "<xsappname>.<Scope>" — scopes of other applications are ignored
                        if (!name.startsWith(xsappname ~ ".")) continue;
                        name = name[xsappname.length + 1 .. $];
                        p.roles ~= name;
                    }
                    try {
                        auto scope_ = name.to!Scope;
                        if (!p.has(scope_)) p.scopes ~= scope_;
                    } catch (ConvException) {
                    }
                }
            }
        }
        if (!p.userId.length) throw new AuthenticationException("error.tokenInvalid");
        return p;
    }

    void revoke(string tokenId, long expiresAt) {
        if (tokenId.length) revoked[tokenId] = expiresAt;
    }

    void purgeRevoked() {
        immutable now = clock.nowUnix();
        string[] expired;
        foreach (id, exp; revoked) if (exp < now) expired ~= id;
        foreach (id; expired) revoked.remove(id);
    }

    /// XSUAA signs tokens of every application in the subaccount with the same key, so the audience must match:
    /// our client id or xsappname in "aud" (also as "<xsappname>.<scope>"), or a token requested by our client.
    private bool issuedForThisApp(Json c) {
        if (s(c, "cid") == clientId || s(c, "client_id") == clientId || s(c, "azp") == clientId) return true;
        bool matches(string aud) {
            return aud == clientId || aud == xsappname || aud.startsWith(xsappname ~ ".");
        }
        auto aud = "aud" in c;
        if (aud is null) return false;
        if (aud.type == Json.Type.string) return matches(aud.get!string);
        if (aud.type == Json.Type.array)
            foreach (a; (*aud).byValue)
                if (a.type == Json.Type.string && matches(a.get!string)) return true;
        return false;
    }

    private static long n(Json c, string key) {
        auto p = key in c;
        return p !is null && p.type == Json.Type.int_ ? p.get!long : 0;
    }

    private static string s(Json c, string key) {
        auto p = key in c;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }
}

unittest {
    import uim.platform.ewm.infrastructure.configuration.system : SystemClock;

    auto svc = JwtTokenService.local("s3cret", "iss", "aud", 5, new SystemClock);
    Principal p;
    p.userId = "USR-1";
    p.username = "planner";
    p.tenantId = "t1";
    p.roles = ["WarehouseClerk"];
    p.scopes = [Scope.Display, Scope.Edit];
    auto t = svc.issue(p);
    auto back = svc.verify(t.token);
    assert(back.userId == "USR-1" && back.tenantId == "t1" && back.has(Scope.Edit) && !back.has(Scope.Admin));
    assert(back.signedInAt > 0 && back.tokenVersion == 0);

    auto xs = JwtTokenService.xsuaa("ewm!t1", "KEY", new SystemClock, "sb-ewm!t1");
    assert(xs.issuedForThisApp(Json(["cid": Json("sb-ewm!t1")])));
    assert(xs.issuedForThisApp(Json(["aud": Json([Json("openid"), Json("ewm!t1")])])));
    assert(!xs.issuedForThisApp(Json(["aud": Json([Json("other!t1")]), "cid": Json("sb-other!t1")])));
    assert(!xs.issuedForThisApp(Json.emptyObject));

    svc.revoke(back.tokenId, back.expiresAt);
    bool rejected;
    try svc.verify(t.token); catch (AuthenticationException) rejected = true;
    assert(rejected);
}
