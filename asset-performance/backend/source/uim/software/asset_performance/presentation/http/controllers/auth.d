/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.controllers.auth;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application;
import uim.software.asset_performance.infrastructure.configuration;
import uim.software.asset_performance.infrastructure.serialization;
import uim.software.asset_performance.presentation.http.support;
import uim.software.asset_performance.presentation.http.middleware;

@safe:

Json principalJson(in Principal p) {
    auto j = Json.emptyObject;
    j["id"] = p.userId;
    j["username"] = p.username;
    j["displayName"] = p.displayName;
    j["email"] = p.email;
    j["tenant"] = p.tenant;
    j["language"] = p.language;
    j["authSource"] = p.authSource;
    j["roles"] = valueToJson(AccessPolicy.effectiveRoles(p));
    auto perms = Json.emptyObject;
    perms["read"] = AccessPolicy.allows(p, Permission.read);
    perms["write"] = AccessPolicy.allows(p, Permission.write);
    perms["admin"] = AccessPolicy.allows(p, Permission.administer);
    j["permissions"] = perms;
    return j;
}

/// /api/v1/auth: config, login, me, refresh, logout, password.
class AuthController {
    private IAuthenticate uc;
    private ITokenService tokens;
    private AuthMiddleware auth;
    private const AppConfig config;

    this(IAuthenticate uc, ITokenService tokens, AuthMiddleware auth, in AppConfig config) {
        this.uc = uc;
        this.tokens = tokens;
        this.auth = auth;
        this.config = config;
    }

    void registerRoutes(URLRouter router) {
        router.get("/api/v1/auth/config", &authConfig);
        router.post("/api/v1/auth/login", &login);
        router.get("/api/v1/auth/me", &me);
        router.post("/api/v1/auth/refresh", &refresh);
        router.post("/api/v1/auth/logout", &logout);
        router.put("/api/v1/auth/password", &password);
    }

    void authConfig(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        auto j = Json.emptyObject;
        j["mode"] = config.auth.mode;
        j["localLogin"] = config.localLogin;
        j["xsuaaLogin"] = config.xsuaaLogin;
        j["tokenTtlMinutes"] = config.auth.tokenTtlMinutes;
        j["languages"] = valueToJson(["en", "de"]);
        writeJson(res, j);
    }

    void login(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            if (!config.localLogin) throw new DomainException("localLoginDisabled", "Local login disabled");
            auto j = jsonBody(req);
            LoginRequest r;
            r.username = j["username"].opt!string("");
            r.password = j["password"].opt!string("");
            auto result = uc.login(r);
            writeJson(res, tokenJson(result.token, result.expiresAt, result.principal));
        });
    }

    void me(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () { writeJson(res, principalJson(auth.authenticate(req))); });
    }

    /// Sliding session: exchanges a valid local token for a fresh one.
    void refresh(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            if (p.authSource != "local") throw new DomainException("externalIdentity", "Managed by IdP");
            auto issued = tokens.issue(p);
            writeJson(res, tokenJson(issued.token, issued.expiresAt, p));
        });
    }

    /// Tokens are stateless; the client discards its token. Kept for symmetry and auditing.
    void logout(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        res.statusCode = 204;
        res.writeVoidBody();
    }

    void password(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            auto j = jsonBody(req);
            uc.changePassword(p, j["currentPassword"].opt!string(""), j["newPassword"].opt!string(""));
            res.statusCode = 204;
            res.writeVoidBody();
        });
    }

    private static Json tokenJson(string token, long expiresAt, in Principal p) {
        auto j = Json.emptyObject;
        j["token"] = token;
        j["tokenType"] = "Bearer";
        j["expiresAt"] = expiresAt;
        j["user"] = principalJson(p);
        return j;
    }
}
