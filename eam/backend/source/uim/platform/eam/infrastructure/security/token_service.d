/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.security.token_service;

import std.algorithm.searching : canFind, startsWith;
import std.conv : ConvException, to;
import std.string : indexOf;
import vibe.data.json : Json;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.security.jwt;
import uim.platform.eam.infrastructure.security.random : randomHex;
import uim.platform.eam.ports.services;

@safe:

/// JWT token service.
/// local: issues and verifies HS256 tokens of the built-in IAM.
/// xsuaa: verifies RS256 tokens issued by SAP XSUAA (forwarded by the approuter); scopes "<xsappname>.<Scope>".
///        Tokens issued for another application (audience) are rejected.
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

    static JwtTokenService xsuaa(string xsappname, string verificationKey, IClock clock, string clientId = "") {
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
        claims["ver"] = p.sessionVersion;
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
            if (_mode == "xsuaa" && !isForApplication(d.claims, xsappname, clientId))
                throw new JwtException("wrong audience");
        } catch (JwtException e) {
            throw new AuthenticationException(e.msg == "token expired" ? "error.tokenExpired" : "error.tokenInvalid");
        }

        auto c = d.claims;
        Principal p;
        p.tokenId = s(c, "jti");
        if (p.tokenId.length && p.tokenId in revoked)
            throw new AuthenticationException("error.tokenRevoked");
        p.expiresAt = c["exp"].get!long;
        if (auto ver = "ver" in c)
            if (ver.type == Json.Type.int_) p.sessionVersion = ver.get!long;
        p.userId = s(c, "sub").length ? s(c, "sub") : s(c, "user_id");
        // client-credentials tokens (e.g. the SaaS registry calling the subscription callbacks) carry no user name
        p.username = s(c, "user_name").length ? s(c, "user_name") : s(c, "client_id");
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

    /// XSUAA audience check: the token was issued to this application's client, or names the application in "aud"
    /// (plain or as "<xsappname>.<part>"); without "aud" the audience follows from the scopes.
    static bool isForApplication(Json claims, string xsappname, string clientId) {
        if (clientId.length && (s(claims, "cid") == clientId || s(claims, "client_id") == clientId
                || s(claims, "azp") == clientId))
            return true;
        bool matches(string value) {
            return (clientId.length && value == clientId)
                || (xsappname.length && (value == xsappname || value.startsWith(xsappname ~ ".")));
        }
        bool any(string claim, out bool present) {
            auto v = claim in claims;
            if (v is null) return false;
            if (v.type == Json.Type.string) {
                present = v.get!string.length > 0;
                return matches(v.get!string);
            }
            if (v.type != Json.Type.array) return false;
            present = v.length > 0;
            foreach (x; (*v).byValue)
                if (x.type == Json.Type.string && matches(x.get!string)) return true;
            return false;
        }
        bool present;
        if (any("aud", present)) return true;
        return !present && any("scope", present);
    }

    private static string s(Json c, string key) {
        auto p = key in c;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }
}

unittest {
    import uim.platform.eam.infrastructure.configuration.system : SystemClock;

    auto svc = JwtTokenService.local("s3cret", "iss", "aud", 5, new SystemClock);
    Principal p;
    p.userId = "USR-1";
    p.username = "planner";
    p.tenantId = "t1";
    p.roles = ["Buyer"];
    p.scopes = [Scope.Display, Scope.Edit];
    auto t = svc.issue(p);
    auto back = svc.verify(t.token);
    assert(back.userId == "USR-1" && back.tenantId == "t1" && back.has(Scope.Edit) && !back.has(Scope.Admin));
    svc.revoke(back.tokenId, back.expiresAt);
    bool rejected;
    try svc.verify(t.token); catch (AuthenticationException) rejected = true;
    assert(rejected);
}

unittest {
    import vibe.data.json : parseJsonString;

    bool ok(string claims) {
        return JwtTokenService.isForApplication(parseJsonString(claims), "eam!t1", "sb-eam!t1");
    }
    assert(ok(`{"cid":"sb-eam!t1"}`) && ok(`{"aud":["openid","eam!t1"]}`) && ok(`{"aud":"eam!t1.sub"}`));
    assert(ok(`{"scope":["eam!t1.Display"]}`) && ok(`{"aud":[],"scope":["eam!t1.Display"]}`));
    assert(!ok(`{}`) && !ok(`{"aud":["other!t1"],"scope":["eam!t1.Display"]}`) && !ok(`{"aud":["eam!t10"]}`));
}
