/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.security.token_service;

import std.algorithm.searching : canFind, startsWith;
import std.string : strip;
import vibe.data.json;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.infrastructure.configuration;
import uim.software.asset_performance.infrastructure.security.jwt;
import uim.software.asset_performance.infrastructure.security.random;

@safe:

/// JWT bearer tokens: issues HS256 tokens for local logins and accepts RS256 tokens
/// issued by SAP XSUAA (forwarded by the approuter), depending on `auth.mode`.
class JwtTokenService : ITokenService {
    enum leewaySeconds = 30;

    private AuthConfig cfg;
    private bool acceptLocal, acceptXsuaa;
    private immutable(ubyte)[] secret;
    private IClock clock;

    this(in AppConfig config, IClock clock) {
        this.cfg = config.auth;
        this.acceptLocal = config.localLogin;
        this.acceptXsuaa = config.xsuaaLogin && config.auth.xsuaaVerificationKey.length > 0;
        this.secret = cast(immutable(ubyte)[]) config.auth.jwtSecret;
        this.clock = clock;
    }

    Issued issue(in Principal p) {
        if (secret.length == 0) throw new Exception("JWT secret not configured");
        immutable now = clock.nowUnix();
        immutable exp = now + cfg.tokenTtlMinutes * 60L;
        auto scopes = Json.emptyArray;
        foreach (r; p.roles) scopes ~= Json(r);
        auto payload = Json.emptyObject;
        payload["iss"] = cfg.issuer;
        payload["aud"] = cfg.audience;
        payload["sub"] = p.userId;
        payload["user_name"] = p.username;
        payload["name"] = p.displayName;
        payload["email"] = p.email;
        payload["zid"] = p.tenant;
        payload["lang"] = p.language;
        payload["scope"] = scopes;
        payload["iat"] = now;
        payload["nbf"] = now;
        payload["exp"] = exp;
        payload["jti"] = randomHex(12);
        payload["auth"] = "local";
        return Issued(Jwt.signHS256(payload, secret), exp);
    }

    bool verify(string token, out Principal p, out string error) {
        JwtParts parts;
        if (!Jwt.decode(token.strip, parts, error)) return false;
        immutable alg = str(parts.header, "alg");
        immutable now = clock.nowUnix();

        if (alg == "HS256" && acceptLocal) {
            if (!Jwt.verifyHS256(parts, secret)) { error = "tokenSignature"; return false; }
            if (str(parts.payload, "iss") != cfg.issuer || !audienceMatches(parts.payload["aud"], cfg.audience)) {
                error = "tokenIssuer";
                return false;
            }
        } else if (alg == "RS256" && acceptXsuaa) {
            if (!Jwt.verifyRS256(parts, cfg.xsuaaVerificationKey)) { error = "tokenSignature"; return false; }
        } else {
            error = "tokenAlgorithm"; // also rejects "none"
            return false;
        }

        immutable exp = num(parts.payload, "exp");
        if (exp == 0 || now > exp + leewaySeconds) { error = "tokenExpired"; return false; }
        immutable nbf = num(parts.payload, "nbf");
        if (nbf > 0 && now + leewaySeconds < nbf) { error = "tokenNotYetValid"; return false; }

        p = alg == "HS256" ? localPrincipal(parts.payload) : xsuaaPrincipal(parts.payload);
        if (p.username.length == 0) { error = "tokenSubject"; return false; }
        return true;
    }

    private Principal localPrincipal(Json c) {
        Principal p;
        p.userId = str(c, "sub");
        p.username = str(c, "user_name");
        p.displayName = str(c, "name");
        p.email = str(c, "email");
        p.tenant = str(c, "zid");
        p.language = str(c, "lang").length ? str(c, "lang") : "en";
        p.roles = list(c, "scope");
        p.authSource = "local";
        return p;
    }

    /// XSUAA scopes look like "<xsappname>.APM.Edit": only scopes of this app are kept.
    private Principal xsuaaPrincipal(Json c) {
        Principal p;
        p.userId = str(c, "user_id").length ? str(c, "user_id") : str(c, "sub");
        p.username = str(c, "user_name");
        immutable given = str(c, "given_name"), family = str(c, "family_name");
        p.displayName = (given ~ " " ~ family).strip;
        if (p.displayName.length == 0) p.displayName = p.username;
        p.email = str(c, "email");
        p.tenant = str(c, "zid").length ? str(c, "zid") : cfg.defaultTenant;
        p.authSource = "xsuaa";
        immutable prefix = cfg.xsappname ~ ".";
        foreach (s; list(c, "scope"))
            if (cfg.xsappname.length && s.startsWith(prefix)) p.roles ~= s[prefix.length .. $];
        return p;
    }

    private static bool audienceMatches(Json aud, string expected) @trusted {
        if (aud.type == Json.Type.string) return aud.get!string == expected;
        if (aud.type == Json.Type.array) foreach (a; aud) if (a.type == Json.Type.string && a.get!string == expected) return true;
        return false;
    }

    private static string str(Json j, string k) {
        auto v = k in j;
        return v !is null && v.type == Json.Type.string ? v.get!string : null;
    }

    private static long num(Json j, string k) {
        auto v = k in j;
        if (v is null) return 0;
        if (v.type == Json.Type.int_) return v.get!long;
        if (v.type == Json.Type.float_) return cast(long) v.get!double;
        return 0;
    }

    private static string[] list(Json j, string k) @trusted {
        string[] r;
        auto v = k in j;
        if (v !is null && v.type == Json.Type.array)
            foreach (s; *v) if (s.type == Json.Type.string) r ~= s.get!string;
        return r;
    }
}
