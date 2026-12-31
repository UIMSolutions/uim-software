/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.controllers.tenants;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;

@safe:

/// Tenant administration of the platform operator (scope TenantAdmin in the provider tenant):
///   GET/POST /api/v1/platform/tenants
///   GET/PUT/PATCH/DELETE /api/v1/platform/tenants/:id   (DELETE: suspended tenants only, purges their data)
class TenantController {
    private ManageTenantsUseCase tenants;

    this(ManageTenantsUseCase tenants) {
        this.tenants = tenants;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/platform/tenants", api.secured(&list));
        router.post("/api/v1/platform/tenants", api.secured(&create));
        router.get("/api/v1/platform/tenants/:id", api.secured(&getOne));
        router.put("/api/v1/platform/tenants/:id", api.secured(&update));
        router.patch("/api/v1/platform/tenants/:id", api.secured(&update));
        router.delete_("/api/v1/platform/tenants/:id", api.secured(&remove));
    }

    private void list(ref ApiContext ctx) {
        auto arr = tenants.list(ctx.principal);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getOne(ref ApiContext ctx) {
        ctx.send(tenants.get(ctx.principal, ctx.param("id")));
    }

    private void create(ref ApiContext ctx) {
        auto t = tenants.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/platform/tenants/" ~ t["id"].get!string;
        ctx.send(t, 201);
    }

    private void update(ref ApiContext ctx) {
        ctx.send(tenants.update(ctx.principal, ctx.param("id"), ctx.body_));
    }

    private void remove(ref ApiContext ctx) {
        auto removed = tenants.remove(ctx.principal, ctx.param("id"));
        ctx.send(Json(["removedDocuments": Json(cast(long) removed)]));
    }
}
