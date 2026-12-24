/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.presentation.http.controllers.system;

import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.ps.application;
import uim.platform.ps.domain;
import uim.platform.ps.infrastructure.container : Container;
import uim.platform.ps.presentation.http.openapi;
import uim.platform.ps.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, overview, notification center, central search and the project analyses:
///   GET  /api/v1/ps/overview                             KPIs, attention, finances, pending decisions, projects at risk
///   GET  /api/v1/ps/notifications?top=&unread=           inbox of the user plus the attention items
///   POST /api/v1/ps/notifications/:id/read               mark one read
///   POST /api/v1/ps/notifications/read-all               mark all read
///   DELETE /api/v1/ps/notifications/:id                  dismiss one
///   DELETE /api/v1/ps/notifications                      dismiss all
///   GET  /api/v1/ps/search?q=&top=                       central search over all entity sets
///   GET  /api/v1/ps/projects/:id/structure               WBS elements, activities and milestones, top down
///   GET  /api/v1/ps/projects/:id/cost-report             budget, planned, actual and committed costs by category
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("ps"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/ps/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/ps/overview", api.secured(&overview));
        router.get("/api/v1/ps/summary", api.secured(&overview));
        router.get("/api/v1/ps/notifications", api.secured(&notifications));
        router.post("/api/v1/ps/notifications/read-all", api.secured(&readAll));
        router.post("/api/v1/ps/notifications/:id/read", api.secured(&read));
        router.delete_("/api/v1/ps/notifications", api.secured(&dismissAll));
        router.delete_("/api/v1/ps/notifications/:id", api.secured(&dismiss));
        router.get("/api/v1/ps/search", api.secured(&search));
        router.get("/api/v1/ps/projects/:id/structure", api.secured(&structure));
        router.get("/api/v1/ps/projects/:id/cost-report", api.secured(&costReport));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Project System";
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

    /// Inbox (translated into the language of the request) plus the attention items of the overview.
    private void notifications(ref ApiContext ctx) {
        auto language = ctx.language;
        auto messages = c.messages;
        immutable top = bounded(ctx.query("top"), 50, 1, 200);
        immutable unreadOnly = ctx.query("unread") == "true";
        auto inbox = c.notifications.inbox(ctx.principal,
            (string key, const string[] args) @safe => messages.text(language, key, args), top, unreadOnly);
        auto attention = c.overview.attention(ctx.principal);
        inbox["attention"] = attention["items"];
        inbox["attentionTotal"] = attention["total"];
        ctx.send(inbox);
    }

    private void read(ref ApiContext ctx) {
        c.notifications.markRead(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void readAll(ref ApiContext ctx) {
        c.notifications.markAllRead(ctx.principal);
        ctx.noContent();
    }

    private void dismiss(ref ApiContext ctx) {
        c.notifications.dismiss(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void dismissAll(ref ApiContext ctx) {
        c.notifications.dismissAll(ctx.principal);
        ctx.noContent();
    }

    private void search(ref ApiContext ctx) {
        ctx.send(c.search.search(ctx.principal, ctx.query("q"), bounded(ctx.query("top"), 5, 1, 50)));
    }

    private void structure(ref ApiContext ctx) {
        ctx.send(c.operations.structure(ctx.principal, ctx.param("id")));
    }

    private void costReport(ref ApiContext ctx) {
        ctx.send(c.operations.costReport(ctx.principal, ctx.param("id")));
    }

    private static size_t bounded(string value, size_t fallback, size_t lowest, size_t highest) {
        size_t n = fallback;
        try {
            if (value.length) n = value.to!size_t;
        } catch (ConvException) {
        }
        return n < lowest ? lowest : (n > highest ? highest : n);
    }
}
