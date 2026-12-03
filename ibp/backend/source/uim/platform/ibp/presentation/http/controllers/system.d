/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.presentation.http.controllers.system;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.ibp.application;
import uim.platform.ibp.domain;
import uim.platform.ibp.infrastructure.container : Container;
import uim.platform.ibp.presentation.http.openapi;
import uim.platform.ibp.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, launchpad overview and S&OP cycle readiness.
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("ibp"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/ibp/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/ibp/overview", api.secured(&overview));
        router.get("/api/v1/ibp/summary", api.secured(&overview));
        router.get("/api/v1/ibp/sop-cycles/:id/readiness", api.secured(&readiness));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Integrated Business Planning";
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
        auto r = c.sopReadiness.readiness(ctx.principal, ctx.param("id"));
        ctx.send(readinessView(r, c.sopReadiness.minCoverage));
    }
}
