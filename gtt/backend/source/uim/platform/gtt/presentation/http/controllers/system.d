/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.presentation.http.controllers.system;

import std.conv : ConvException, to;
import std.meta : AliasSeq;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.gtt.application;
import uim.platform.gtt.domain;
import uim.platform.gtt.infrastructure.container : Container;
import uim.platform.gtt.presentation.http.openapi;
import uim.platform.gtt.presentation.http.pipeline;

@safe:

/// Health, metrics, metadata, OpenAPI, overview, notification center, central search and the tracking operations:
///   GET  /api/v1/gtt/overview                             KPIs, attention, punctuality, arrivals
///   GET  /api/v1/gtt/notifications?top=&unread=           inbox of the user plus the attention items
///   POST /api/v1/gtt/notifications/:id/read               mark one read
///   POST /api/v1/gtt/notifications/read-all               mark all read
///   DELETE /api/v1/gtt/notifications/:id                  dismiss one
///   DELETE /api/v1/gtt/notifications                      dismiss all
///   GET  /api/v1/gtt/search?q=&top=                       central search over all entity sets
///   POST /api/v1/gtt/ingest                               batch of tracking events
///   POST /api/v1/gtt/tracking-events/:id/reprocess        match an event again
///   GET  /api/v1/gtt/<documents or processes>/:id/timeline  events and expected events of an object
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("gtt"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/gtt/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/gtt/overview", api.secured(&overview));
        router.get("/api/v1/gtt/summary", api.secured(&overview));
        router.get("/api/v1/gtt/notifications", api.secured(&notifications));
        router.post("/api/v1/gtt/notifications/read-all", api.secured(&readAll));
        router.post("/api/v1/gtt/notifications/:id/read", api.secured(&read));
        router.delete_("/api/v1/gtt/notifications", api.secured(&dismissAll));
        router.delete_("/api/v1/gtt/notifications/:id", api.secured(&dismiss));
        router.get("/api/v1/gtt/search", api.secured(&search));
        router.post("/api/v1/gtt/ingest", api.secured(&ingest));
        router.post("/api/v1/gtt/tracking-events/:id/reprocess", api.secured(&reprocess));
        static foreach (T; AliasSeq!(TrackedDocuments, TrackedProcess))
            router.get("/api/v1/gtt/" ~ T.entitySet ~ "/:id/timeline", api.secured(&timeline!T));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Global Track and Trace";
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

    private void ingest(ref ApiContext ctx) {
        auto result = c.operations.ingest(ctx.principal, ctx.body_);
        ctx.send(result, result["accepted"].get!long > 0 ? 201 : 400);
    }

    private void reprocess(ref ApiContext ctx) {
        auto event = c.operations.reprocess(ctx.principal, ctx.param("id"));
        ctx.send(toJson(event));
    }

    private void timeline(T)(ref ApiContext ctx) {
        ctx.send(c.operations.timeline!T(ctx.principal, ctx.param("id")));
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
