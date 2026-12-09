/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.presentation.http.controllers.system;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import neko.services.mes.application;
import neko.services.mes.domain;
import neko.services.mes.infrastructure.container : Container;
import neko.services.mes.presentation.http.openapi;
import neko.services.mes.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, launchpad overview and completion readiness, batch genealogy and OEE.
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("mes"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/mes/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/mes/overview", api.secured(&overview));
        router.get("/api/v1/mes/summary", api.secured(&overview));
        router.get("/api/v1/mes/production-orders/:id/readiness", api.secured(&readiness));
        router.get("/api/v1/mes/batches/:id/genealogy", api.secured(&genealogy));
        router.get("/api/v1/mes/performance", api.secured(&performance));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Manufacturing Execution System";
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

    private void readiness(ref ApiContext ctx) {
        auto r = c.operations.readiness(ctx.principal, ctx.param("id"));
        ctx.send(readinessView(r, c.operations.settings.underdeliveryTolerance));
    }

    private void genealogy(ref ApiContext ctx) {
        ctx.send(c.operations.genealogy(ctx.principal, ctx.param("id")));
    }

    /// OEE per work center for a day (?day=yyyy-mm-dd, default today).
    private void performance(ref ApiContext ctx) {
        requireScope(ctx.principal, Scope.Display);
        auto day = ctx.query("day");
        if (!isIsoDate(day)) day = c.clock.nowIso()[0 .. 10];
        ctx.send(c.operations.performance(ctx.principal.tenantId, day));
    }
}
