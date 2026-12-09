/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.presentation.http.controllers.system;

import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.siem.application;
import uim.platform.siem.domain;
import uim.platform.siem.infrastructure.container : Container;
import uim.platform.siem.presentation.http.openapi;
import uim.platform.siem.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, launchpad overview, notifications, central search and the procurement
/// actions:
///   GET  /api/v1/siem/overview                               KPIs, alerts, procurement figures, deliveries due
///   GET  /api/v1/siem/notifications                          exceptions for the notification bell
///   GET  /api/v1/siem/search?q=&top=                         central search over all entity sets
///   POST /api/v1/siem/purchase-requisitions/:id/convert      requisition → purchase order
///   GET  /api/v1/siem/materials/:id/stock                    stock overview of a material
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("siem"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/siem/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/siem/overview", api.secured(&overview));
        router.get("/api/v1/siem/summary", api.secured(&overview));
        router.get("/api/v1/siem/notifications", api.secured(&notifications));
        router.get("/api/v1/siem/search", api.secured(&search));
        router.post("/api/v1/siem/purchase-requisitions/:id/convert", api.secured(&convert));
        // v0 path of the conversion, kept for existing clients
        router.post("/api/v1/siem/purchase-requisition-conversions/:id", api.secured(&convert));
        router.get("/api/v1/siem/materials/:id/stock", api.secured(&materialStock));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Materials Management";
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

    private void convert(ref ApiContext ctx) {
        auto order = c.procurement.convertRequisition(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/siem/purchase-orders/" ~ order.id;
        ctx.send(toJson(order), 201);
    }

    private void materialStock(ref ApiContext ctx) {
        ctx.send(c.procurement.materialStock(ctx.principal, ctx.param("id")));
    }
}
