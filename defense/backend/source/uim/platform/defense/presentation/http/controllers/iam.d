/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.http.controllers.iam;

import std.algorithm.comparison : min;
import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.defense.application.dtos;
import uim.platform.defense.domain;
import uim.platform.defense.ports.usecases : IManageRoles, IManageUsers;
import uim.platform.defense.presentation.http.pipeline;

@safe:

/// Identity & access management API (scope Admin):
///   GET/POST /api/v1/iam/users, GET/PUT/DELETE /api/v1/iam/users/:id
///   GET/POST /api/v1/iam/roles, GET/PUT/DELETE /api/v1/iam/roles/:name
///   GET /api/v1/iam/audit
class IamController {
    private IManageUsers iam;
    private IManageRoles roles;

    this(IManageUsers iam, IManageRoles roles) {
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
        router.get("/api/v1/iam/roles", api.secured(&listRoles));
        router.post("/api/v1/iam/roles", api.secured(&createRole));
        router.get("/api/v1/iam/roles/:name", api.secured(&getRole));
        router.put("/api/v1/iam/roles/:name", api.secured(&updateRole));
        router.patch("/api/v1/iam/roles/:name", api.secured(&updateRole));
        router.delete_("/api/v1/iam/roles/:name", api.secured(&removeRole));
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

    private void listRoles(ref ApiContext ctx) {
        auto arr = Json.emptyArray;
        foreach (ref r; roles.list(ctx.principal)) arr ~= roleView(r);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getRole(ref ApiContext ctx) {
        auto r = roles.get(ctx.principal, ctx.param("name"));
        ctx.send(roleView(r));
    }

    private void createRole(ref ApiContext ctx) {
        auto r = roles.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/iam/roles/" ~ r.name;
        ctx.send(roleView(r), 201);
    }

    private void updateRole(ref ApiContext ctx) {
        auto r = roles.update(ctx.principal, ctx.param("name"), ctx.body_);
        ctx.send(roleView(r));
    }

    private void removeRole(ref ApiContext ctx) {
        roles.remove(ctx.principal, ctx.param("name"));
        ctx.noContent();
    }

    private void auditTrail(ref ApiContext ctx) {
        size_t max = 200;
        auto top = ctx.query("$top", ctx.query("top"));
        try {
            if (top.length) max = min(top.to!size_t, 1000);
        } catch (ConvException) {
            throw new ValidationException([FieldError("$top", "validation.type")]);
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
