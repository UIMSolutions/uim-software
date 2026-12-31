/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.security.token_service;

import std.algorithm.searching : canFind, startsWith;
import std.conv : ConvException, to;
import std.string : indexOf;
import vibe.data.json : Json;
import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.security.jwt;
import uim.platform.defense.infrastructure.security.random : randomHex;
import uim.platform.defense.ports.services;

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

    static JwtTokenService xsuaa(string xsappname, string verificationKey, IClock clock) {
        auto s = new JwtTokenService;
        s._mode = "xsuaa";
        s.xsappname = xsappname;
        s.verificationKey = verificationKey;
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
        claims["ver"] = p.sessionEpoch;
        claims["user_name"] = p.username;
        claims["name"] = p.displayName;
        claims["zid"] = p.tenantId;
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
        Principal p;
        p.tokenId = s(c, "jti");
        if (p.tokenId.length && p.tokenId in revoked)
            throw new AuthenticationException("error.tokenRevoked");
        p.expiresAt = c["exp"].get!long;
        p.userId = s(c, "sub").length ? s(c, "sub") : s(c, "user_id");
        p.username = s(c, "user_name");
        if (auto ver = "ver" in c)
            if (ver.type == Json.Type.int_) p.sessionEpoch = ver.get!long;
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

    private static string s(Json c, string key) {
        auto p = key in c;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }
}

unittest {
    import uim.platform.defense.infrastructure.configuration.system : SystemClock;

    auto svc = JwtTokenService.local("s3cret", "iss", "aud", 5, new SystemClock);
    Principal p;
    p.userId = "USR-1";
    p.username = "planner";
    p.tenantId = "t1";
    p.roles = ["Planner"];
    p.scopes = [Scope.Display, Scope.Edit];
    auto t = svc.issue(p);
    auto back = svc.verify(t.token);
    assert(back.userId == "USR-1" && back.tenantId == "t1" && back.has(Scope.Edit) && !back.has(Scope.Admin));
    svc.revoke(back.tokenId, back.expiresAt);
    bool rejected;
    try svc.verify(t.token); catch (AuthenticationException) rejected = true;
    assert(rejected);
}
