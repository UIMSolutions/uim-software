/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.controllers.auth;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.container : Container;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;

@safe:

/// Authentication API:
///   GET  /api/v1/auth/config     public: auth mode, languages
///   POST /api/v1/auth/login      {tenant, username, password} → JWT (empty tenant: provider tenant)
///   POST /api/v1/auth/refresh    new JWT with current roles
///   POST /api/v1/auth/logout     revokes the current JWT
///   GET  /api/v1/auth/me         current principal
///   POST /api/v1/auth/password   {currentPassword, newPassword}
///   GET  /api/v1/auth/profile      own user record (local IAM)
///   PUT  /api/v1/auth/profile      {displayName, email, language}
///   GET  /api/v1/auth/tenant       own tenant (name, limits; provider flag)
class AuthController {
    private Container c;

    this(Container container) {
        this.c = container;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/auth/config", api.open(&config));
        router.post("/api/v1/auth/login", api.open(&login));
        router.post("/api/v1/auth/refresh", api.secured(&refresh));
        router.post("/api/v1/auth/logout", api.secured(&logout));
        router.get("/api/v1/auth/me", api.secured(&me));
        router.post("/api/v1/auth/password", api.secured(&password));
        router.get("/api/v1/auth/profile", api.secured(&profile));
        router.put("/api/v1/auth/profile", api.secured(&updateProfile));
        router.patch("/api/v1/auth/profile", api.secured(&updateProfile));
        router.get("/api/v1/auth/tenant", api.secured(&tenant));
    }

    private void config(ref ApiContext ctx) {
        auto j = Json.emptyObject;
        j["mode"] = c.tokens.mode;
        j["localLogin"] = c.tokens.canIssue;
        auto langs = Json.emptyArray;
        foreach (l; c.messages.languages) langs ~= Json(l);
        j["languages"] = langs;
        j["language"] = ctx.language;
        j["storage"] = c.store.kind;
        j["multiTenant"] = true;
        j["defaultTenant"] = c.tenantDirectory.providerTenant;
        j["minPasswordLength"] = cast(long) c.config.auth.minPasswordLength;
        ctx.send(j);
    }

    private void login(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        auto result = c.authentication.login(str(body_, "tenant"), str(body_, "username"), str(body_, "password"));
        ctx.send(tokenResponse(result));
    }

    private void refresh(ref ApiContext ctx) {
        auto result = c.authentication.refresh(ctx.principal);
        ctx.send(tokenResponse(result));
    }

    private void logout(ref ApiContext ctx) {
        c.authentication.logout(ctx.principal);
        ctx.noContent();
    }

    private void me(ref ApiContext ctx) {
        auto j = principalView(ctx.principal);
        j["tenantName"] = c.tenantDirectory.nameOf(ctx.principal.tenantId);
        j["provider"] = c.tenantDirectory.isProvider(ctx.principal.tenantId);
        ctx.send(j);
    }

    private void tenant(ref ApiContext ctx) {
        ctx.send(c.tenants.current(ctx.principal));
    }

    private void password(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        c.authentication.changePassword(ctx.principal, str(body_, "currentPassword"), str(body_, "newPassword"));
        ctx.noContent();
    }

    /// Own profile; identities of an external provider (XSUAA) are shown read-only from the token.
    private void profile(ref ApiContext ctx) {
        User u;
        ctx.send(c.authentication.tryProfile(ctx.principal, u) ? profileView(u, true) : externalProfile(ctx.principal));
    }

    /// PUT and PATCH: fields missing in the body keep their stored value (e.g. {"language": "de"} only).
    private void updateProfile(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        User current;
        if (!c.authentication.tryProfile(ctx.principal, current))
            throw new ConflictException("error.profileExternal");
        string field(string key, string stored) {
            return body_.type == Json.Type.object && key in body_ ? str(body_, key) : stored;
        }
        User u;
        if (!c.authentication.updateProfile(ctx.principal, field("displayName", current.displayName),
                field("email", current.email), field("language", current.language), u))
            throw new ConflictException("error.profileExternal");
        ctx.send(profileView(u, true));
    }

    private Json profileView(const ref User u, bool editable) {
        auto j = userView(u);
        j["editable"] = editable;
        j["localLogin"] = c.tokens.canIssue;
        j["passwordChangedAt"] = u.passwordChangedAt;
        return j;
    }

    private Json externalProfile(const ref Principal p) {
        auto j = principalView(p);
        j["email"] = "";
        j["language"] = "";
        j["editable"] = false;
        j["localLogin"] = false;
        return j;
    }

    private static Json tokenResponse(const ref LoginResult r) {
        auto j = Json.emptyObject;
        j["access_token"] = r.token.token;
        j["token_type"] = "Bearer";
        j["expires_in"] = r.token.expiresIn;
        j["expires_at"] = r.token.expiresAt;
        j["user"] = principalView(r.principal);
        j["tenantId"] = r.principal.tenantId;
        j["language"] = r.user.language;
        return j;
    }

    private static string str(Json j, string key) {
        auto p = key in j;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }
}
