/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.presentation.http.controllers.system;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.etd.application;
import uim.platform.etd.domain;
import uim.platform.etd.infrastructure.container : Container;
import uim.platform.etd.presentation.http.openapi;
import uim.platform.etd.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, launchpad overview and incident response commands.
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("etd"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/etd/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/etd/overview", api.secured(&overview));
        router.get("/api/v1/etd/summary", api.secured(&overview));
        router.get("/api/v1/etd/incidents/:id/assessment", api.secured(&assessment));
        router.post("/api/v1/etd/alerts/:id/escalate", api.secured(&escalate));
        router.post("/api/v1/etd/threat-indicators/:id/sync", api.secured(&syncIndicator));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Enterprise Threat Detection";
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

    private void assessment(ref ApiContext ctx) {
        ctx.send(assessmentView(c.response.assessment(ctx.principal, ctx.param("id"))));
    }

    private void escalate(ref ApiContext ctx) {
        auto incident = c.response.escalate(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(toJson(incident), 201);
    }

    private void syncIndicator(ref ApiContext ctx) {
        auto ioc = c.response.syncIndicator(ctx.principal, ctx.param("id"));
        ctx.send(toJson(ioc));
    }
}
