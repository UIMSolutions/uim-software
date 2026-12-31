/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.controllers.iam;

import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;

@safe:

/// Identity & access management API of a tenant:
///   GET/POST /api/v1/iam/users, GET/PUT/PATCH/DELETE /api/v1/iam/users/:id        (Admin)
///   GET /api/v1/iam/directory          active users for assignee value helps        (Display)
///   GET/POST /api/v1/iam/roles, GET/PUT/PATCH/DELETE /api/v1/iam/roles/:id        (list: Display, rest: Admin)
///   GET /api/v1/iam/scopes             scope catalog of the role editor             (Admin)
///   GET /api/v1/iam/audit              security audit log                           (Admin)
class IamController {
    private ManageUsersUseCase iam;
    private ManageRolesUseCase roles;

    this(ManageUsersUseCase iam, ManageRolesUseCase roles) {
        this.iam = iam;
        this.roles = roles;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/iam/users", api.secured(&list));
        router.post("/api/v1/iam/users", api.secured(&create));
        router.get("/api/v1/iam/users/:id", api.secured(&getOne));
        router.put("/api/v1/iam/users/:id", api.secured(&update));
        router.patch("/api/v1/iam/users/:id", api.secured(&update));
        router.delete_("/api/v1/iam/users/:id", api.secured(&remove));
        router.get("/api/v1/iam/directory", api.secured(&directory));
        router.get("/api/v1/iam/roles", api.secured(&listRoles));
        router.post("/api/v1/iam/roles", api.secured(&createRole));
        router.get("/api/v1/iam/roles/:id", api.secured(&getRole));
        router.put("/api/v1/iam/roles/:id", api.secured(&updateRole));
        router.patch("/api/v1/iam/roles/:id", api.secured(&updateRole));
        router.delete_("/api/v1/iam/roles/:id", api.secured(&removeRole));
        router.get("/api/v1/iam/scopes", api.secured(&scopes));
        router.get("/api/v1/iam/audit", api.secured(&auditTrail));
    }

    private void list(ref ApiContext ctx) {
        auto arr = Json.emptyArray;
        foreach (ref u; iam.list(ctx.principal)) arr ~= userView(u);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getOne(ref ApiContext ctx) {
        auto u = iam.get(ctx.principal, ctx.param("id"));
        ctx.send(userView(u));
    }

    private void create(ref ApiContext ctx) {
        auto u = iam.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/iam/users/" ~ u.id;
        ctx.send(userView(u), 201);
    }

    private void update(ref ApiContext ctx) {
        auto u = iam.update(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(userView(u));
    }

    private void remove(ref ApiContext ctx) {
        iam.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void directory(ref ApiContext ctx) {
        auto arr = iam.directory(ctx.principal);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void listRoles(ref ApiContext ctx) {
        auto arr = roles.list(ctx.principal);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getRole(ref ApiContext ctx) {
        auto r = roles.get(ctx.principal, ctx.param("id"));
        ctx.send(ManageRolesUseCase.view(r));
    }

    private void createRole(ref ApiContext ctx) {
        auto r = roles.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/iam/roles/" ~ r.id;
        ctx.send(ManageRolesUseCase.view(r), 201);
    }

    private void updateRole(ref ApiContext ctx) {
        auto r = roles.update(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(ManageRolesUseCase.view(r));
    }

    private void removeRole(ref ApiContext ctx) {
        roles.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void scopes(ref ApiContext ctx) {
        requireScope(ctx.principal, Scope.Admin);
        ctx.send(Json(["resources": ManageRolesUseCase.scopeCatalog()]));
    }

    private void auditTrail(ref ApiContext ctx) {
        size_t max = 200;
        try {
            auto top = ctx.query("$top", ctx.query("top"));
            if (top.length) max = top.to!size_t;
        } catch (ConvException) {
        }
        auto arr = Json.emptyArray;
        foreach (e; iam.auditTrail(ctx.principal, max)) {
            auto j = Json.emptyObject;
            j["timestamp"] = e.timestamp;
            j["actor"] = e.actor;
            j["action"] = e.action;
            j["target"] = e.target;
            j["success"] = e.success;
            j["detail"] = e.detail;
            arr ~= j;
        }
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }
}
