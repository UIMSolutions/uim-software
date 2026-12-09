/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.http.controllers.system;

import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.eam.application;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.container : Container;
import uim.platform.eam.presentation.http.openapi;
import uim.platform.eam.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, launchpad overview, notifications, central search and the maintenance
/// actions:
///   GET  /api/v1/eam/overview                                   KPIs, alerts, maintenance figures, orders and plans due
///   GET  /api/v1/eam/notifications                              exceptions for the notification bell
///   GET  /api/v1/eam/search?q=&top=                             central search over all entity sets
///   POST /api/v1/eam/maintenance-notifications/:id/order        notification → maintenance order
///   POST /api/v1/eam/maintenance-plans/:id/schedule             orders of the next due date of a plan
///   POST /api/v1/eam/maintenance-plans/schedule                 scheduling run over all due plans
///   GET  /api/v1/eam/equipment/:id/history                      maintenance history of an equipment
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("eam"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/eam/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/eam/overview", api.secured(&overview));
        router.get("/api/v1/eam/summary", api.secured(&overview));
        router.get("/api/v1/eam/notifications", api.secured(&notifications));
        router.get("/api/v1/eam/search", api.secured(&search));
        router.post("/api/v1/eam/maintenance-notifications/:id/order", api.secured(&orderFromNotification));
        // registered before the generic ":id" routes of the entity controllers
        router.post("/api/v1/eam/maintenance-plans/schedule", api.secured(&scheduleDue));
        router.post("/api/v1/eam/maintenance-plans/:id/schedule", api.secured(&schedulePlan));
        router.get("/api/v1/eam/equipment/:id/history", api.secured(&equipmentHistory));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Enterprise Asset Management";
        j["status"] = healthy ? "ok" : "degraded";
        j["storage"] = c.store.kind;
        j["auth"] = c.tokens.mode;
        ctx.send(j, healthy ? 200 : 503);
    }

    private void metrics(ref ApiContext ctx) {
        requireScope(ctx.principal, Scope.Admin);
        ctx.send(c.metrics.snapshot(c.store.kind, c.store.healthy()));
    }

    private void metadata(ref ApiContext ctx) {
        ctx.send(metadataCache);
    }

    private void openApi(ref ApiContext ctx) {
        ctx.send(openApiCache);
    }

    private void overview(ref ApiContext ctx) {
        ctx.send(c.overview.overview(ctx.principal));
    }

    private void notifications(ref ApiContext ctx) {
        ctx.send(c.overview.notifications(ctx.principal));
    }

    private void search(ref ApiContext ctx) {
        size_t top = 5;
        try {
            auto t = ctx.query("top");
            if (t.length) top = t.to!size_t;
        } catch (ConvException) {
        }
        if (top < 1) top = 1;
        if (top > 50) top = 50;
        ctx.send(c.search.search(ctx.principal, ctx.query("q"), top));
    }

    private void orderFromNotification(ref ApiContext ctx) {
        auto order = c.maintenance.createOrderFromNotification(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/eam/maintenance-orders/" ~ order.id;
        ctx.send(toJson(order), 201);
    }

    private void schedulePlan(ref ApiContext ctx) {
        auto orders = c.maintenance.schedulePlan(ctx.principal, ctx.param("id"));
        auto arr = Json.emptyArray;
        foreach (ref o; orders) arr ~= toJson(o);
        ctx.send(Json(["count": Json(cast(long) orders.length), "resources": arr]));
    }

    private void scheduleDue(ref ApiContext ctx) {
        ctx.send(c.maintenance.scheduleDuePlans(ctx.principal));
    }

    private void equipmentHistory(ref ApiContext ctx) {
        ctx.send(c.maintenance.equipmentHistory(ctx.principal, ctx.param("id")));
    }
}
