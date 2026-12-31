/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.http.controllers.auth;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.defense.application.dtos;
import uim.platform.defense.domain;
import uim.platform.defense.presentation.services : Services;
import uim.platform.defense.presentation.http.pipeline;

@safe:

/// Authentication API:
///   GET  /api/v1/auth/config     public: auth mode, languages
///   POST /api/v1/auth/login      {username, password} → JWT
///   POST /api/v1/auth/refresh    new JWT with current roles
///   POST /api/v1/auth/logout     revokes the current JWT
///   GET  /api/v1/auth/me         current principal
///   GET/PUT /api/v1/auth/profile {displayName, email, language}: own profile
///   POST /api/v1/auth/password   {currentPassword, newPassword} → JWT (all other sessions end)
class AuthController {
    private Services c;

    this(Services container) {
        this.c = container;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/auth/config", api.open(&config));
        router.post("/api/v1/auth/login", api.open(&login));
        router.post("/api/v1/auth/refresh", api.session(&refresh));
        router.post("/api/v1/auth/logout", api.session(&logout));
        router.get("/api/v1/auth/me", api.session(&me));
        router.get("/api/v1/auth/profile", api.secured(&profile));
        router.put("/api/v1/auth/profile", api.secured(&updateProfile));
        router.post("/api/v1/auth/password", api.session(&password));
    }

    private void config(ref ApiContext ctx) {
        auto j = Json.emptyObject;
        j["mode"] = c.tokens.mode;
        j["localLogin"] = c.tokens.canIssue;
        auto langs = Json.emptyArray;
        foreach (l; c.messages.languages) langs ~= Json(l);
        j["languages"] = langs;
        j["language"] = ctx.language;
        j["storage"] = c.storageKind;
        ctx.send(j);
    }

    private void login(ref ApiContext ctx) {
        limitLogin(c, ctx.req);
        auto body_ = ctx.body_;
        auto result = c.authentication.login(textOf(body_, "username"), textOf(body_, "password"));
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
        ctx.send(principalView(ctx.principal));
    }

    private void profile(ref ApiContext ctx) {
        auto user = c.profile.get(ctx.principal);
        ctx.send(userView(user));
    }

    private void updateProfile(ref ApiContext ctx) {
        auto user = c.profile.update(ctx.principal, ctx.body_);
        ctx.send(userView(user));
    }

    private void password(ref ApiContext ctx) {
        limitLogin(c, ctx.req);
        auto body_ = ctx.body_;
        auto result = c.authentication.changePassword(ctx.principal, textOf(body_, "currentPassword"), textOf(body_, "newPassword"));
        ctx.send(tokenResponse(result));
    }

    private static Json tokenResponse(const ref LoginResult r) {
        auto j = Json.emptyObject;
        j["access_token"] = r.token.token;
        j["token_type"] = "Bearer";
        j["expires_in"] = r.token.expiresIn;
        j["expires_at"] = r.token.expiresAt;
        j["user"] = principalView(r.principal);
        j["language"] = r.user.language;
        return j;
    }
}
