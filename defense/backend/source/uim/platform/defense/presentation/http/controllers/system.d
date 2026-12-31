/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.http.controllers.system;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.defense.application.dtos;
import uim.platform.defense.domain;
import uim.platform.defense.presentation.services : Services;
import uim.platform.defense.presentation.http.openapi;
import uim.platform.defense.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI and launchpad overview.
class SystemController {
    private Services c;
    private Json metadataCache;
    private Json openApiCache;

    this(Services container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("defense"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/defense/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/defense/overview", api.secured(&overview));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.storageHealthy();
        auto j = Json.emptyObject;
        j["service"] = "Defense & Security";
        j["status"] = healthy ? "ok" : "degraded";
        j["storage"] = c.storageKind;
        j["auth"] = c.tokens.mode;
        ctx.send(j, healthy ? 200 : 503);
    }

    private void metrics(ref ApiContext ctx) {
        requireScope(ctx.principal, Scope.Admin);
        ctx.send(c.metrics.snapshot(c.storageKind, c.storageHealthy()));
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
}
