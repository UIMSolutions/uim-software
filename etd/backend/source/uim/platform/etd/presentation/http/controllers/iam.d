/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.presentation.http.controllers.iam;

import std.algorithm.comparison : min;
import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.etd.application;
import uim.platform.etd.domain;
import uim.platform.etd.ports.services : IClock;
import uim.platform.etd.presentation.http.pipeline;

@safe:

/// Identity & access management API (scope Admin):
///   GET/POST /api/v1/iam/users, GET/PUT/DELETE /api/v1/iam/users/:id
///   POST /api/v1/iam/users/:id/revoke-sessions
///   GET /api/v1/iam/roles, GET /api/v1/iam/audit
class IamController {
    private ManageUsersUseCase iam;
    private IClock clock;

    this(ManageUsersUseCase iam, IClock clock) {
        this.iam = iam;
        this.clock = clock;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/iam/users", api.secured(&list));
        router.post("/api/v1/iam/users", api.secured(&create));
        router.get("/api/v1/iam/users/:id", api.secured(&getOne));
        router.put("/api/v1/iam/users/:id", api.secured(&update));
        router.patch("/api/v1/iam/users/:id", api.secured(&update));
        router.delete_("/api/v1/iam/users/:id", api.secured(&remove));
        router.post("/api/v1/iam/users/:id/revoke-sessions", api.secured(&revokeSessions));
        router.get("/api/v1/iam/roles", api.secured(&roles));
        router.get("/api/v1/iam/audit", api.secured(&auditTrail));
    }

    private void list(ref ApiContext ctx) {
        auto arr = Json.emptyArray;
        foreach (ref u; iam.list(ctx.principal)) arr ~= userView(u, clock.nowIso());
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getOne(ref ApiContext ctx) {
        auto u = iam.get(ctx.principal, ctx.param("id"));
        ctx.send(userView(u, clock.nowIso()));
    }

    private void create(ref ApiContext ctx) {
        auto u = iam.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/iam/users/" ~ u.id;
        ctx.send(userView(u, clock.nowIso()), 201);
    }

    private void update(ref ApiContext ctx) {
        auto u = iam.update(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(userView(u, clock.nowIso()));
    }

    private void remove(ref ApiContext ctx) {
        iam.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void revokeSessions(ref ApiContext ctx) {
        iam.revokeSessions(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void roles(ref ApiContext ctx) {
        requireScope(ctx.principal, Scope.Admin);
        ctx.send(Json(["resources": ManageUsersUseCase.roleCatalog()]));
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
