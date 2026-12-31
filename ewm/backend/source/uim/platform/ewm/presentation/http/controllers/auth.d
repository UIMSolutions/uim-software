/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.http.controllers.auth;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.ewm.application;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.container : Container;
import uim.platform.ewm.presentation.http.pipeline;

@safe:

/// Authentication API:
///   GET  /api/v1/auth/config     public: auth mode, languages
///   POST /api/v1/auth/login      {username, password} → JWT
///   POST /api/v1/auth/refresh    new JWT with current roles
///   POST /api/v1/auth/logout     revokes the current JWT
///   GET  /api/v1/auth/me         current principal
///   GET  /api/v1/auth/profile    own user; PUT {displayName, email, language}
///   POST /api/v1/auth/password   {currentPassword, newPassword} → new JWT, other sessions end
class AuthController {
    private Container c;

    this(Container container) {
        this.c = container;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/auth/config", api.open(&config));
        router.post("/api/v1/auth/login", api.open(&login));
        router.post("/api/v1/auth/refresh", api.account(&refresh));
        router.post("/api/v1/auth/logout", api.account(&logout));
        router.get("/api/v1/auth/me", api.account(&me));
        router.post("/api/v1/auth/password", api.account(&password));
        router.get("/api/v1/auth/profile", api.account(&profile));
        router.put("/api/v1/auth/profile", api.account(&updateProfile));
    }

    private void config(ref ApiContext ctx) {
        auto j = Json.emptyObject;
        j["mode"] = c.tokens.mode;
        j["localLogin"] = c.tokens.canIssue;
        auto langs = Json.emptyArray;
        foreach (ref l; supportedLanguages) langs ~= Json(l.code);
        j["languages"] = langs;
        j["language"] = ctx.language;
        j["storage"] = c.store.kind;
        ctx.send(j);
    }

    private void login(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        auto result = c.authentication.login(str(body_, "username"), str(body_, "password"),
            clientAddress(c, ctx.req));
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

    private void password(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        auto result = c.authentication.changePassword(ctx.principal, str(body_, "currentPassword"),
            str(body_, "newPassword"));
        ctx.send(tokenResponse(result));
    }

    private void profile(ref ApiContext ctx) {
        auto user = c.authentication.profile(ctx.principal);
        ctx.send(profileView(user));
    }

    private void updateProfile(ref ApiContext ctx) {
        auto user = c.authentication.updateProfile(ctx.principal, ctx.body_);
        ctx.send(profileView(user));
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

    private static string str(Json j, string key) {
        auto p = key in j;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }
}
