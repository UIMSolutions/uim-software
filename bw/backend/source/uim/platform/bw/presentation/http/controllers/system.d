/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.presentation.http.controllers.system;

import std.conv : ConvException, to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.bw.application;
import uim.platform.bw.domain;
import uim.platform.bw.infrastructure.container : Container;
import uim.platform.bw.presentation.http.openapi;
import uim.platform.bw.presentation.http.pipeline;
import uim.platform.bw.ports.usecases : ListQuery;

@safe:

/// Health, metrics, metadata, OpenAPI, warehouse overview, notification center, central search, query execution and the
/// warehouse:
///   GET  /api/v1/bw/overview                             KPIs, attention, run metrics, trend, recent / next runs
///   GET  /api/v1/bw/notifications?top=&unread=           inbox of the user plus the attention items
///   POST /api/v1/bw/notifications/:id/read               mark one read
///   POST /api/v1/bw/notifications/read-all               mark all read
///   DELETE /api/v1/bw/notifications/:id                  dismiss one
///   DELETE /api/v1/bw/notifications                      dismiss all
///   GET  /api/v1/bw/search?q=&top=                       central search over all entity sets
///   POST /api/v1/bw/queries/:id/execute                  {language, variables} → result rows (analytic engine)
///   POST /api/v1/bw/process-chains/:id/run               run a chain now → chain run and step logs
///   GET  /api/v1/bw/:set/:id/where-used                  objects that use an object
///   GET  /api/v1/bw/:set/:id/lineage?depth=              dependencies and consumers (graph)
///   GET  /api/v1/bw/:set/:id/runs?top=                   run history of a chain, DTP or query
/// compatibility with the first bw API:
///   GET  /api/v1/bw/search/models?q=                     model search (info objects, providers, queries, ...)
///   GET  /api/v1/bw/data-flows/by-source/:sourceId       data flows of a data source
///   GET  /api/v1/bw/queries/by-provider/:providerId      queries on a provider
///   POST /api/v1/bw/query-executions                     {queryId, language, variables}
///   GET  /api/v1/bw/api-catalog                          published APIs
class SystemController {
    private Container c;
    private Json metadataCache;
    private Json openApiCache;

    this(Container container) {
        this.c = container;
        auto sets = Json.emptyArray;
        static foreach (T; BusinessEntities)
            sets ~= entityMetadata!T();
        metadataCache = Json(["service": Json("bw"), "version": Json("v1"), "entitySets": sets]);
        openApiCache = buildOpenApi();
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/health", api.open(&health));
        router.get("/api/v1/health", api.open(&health));
        router.get("/api/v1/metrics", api.secured(&metrics));
        router.get("/api/v1/bw/$metadata", api.open(&metadata));
        router.get("/api/v1/openapi.json", api.open(&openApi));
        router.get("/api/v1/bw/overview", api.secured(&overview));
        router.get("/api/v1/bw/summary", api.secured(&overview));
        router.get("/api/v1/bw/notifications", api.secured(&notifications));
        router.post("/api/v1/bw/notifications/read-all", api.secured(&readAll));
        router.post("/api/v1/bw/notifications/:id/read", api.secured(&read));
        router.delete_("/api/v1/bw/notifications", api.secured(&dismissAll));
        router.delete_("/api/v1/bw/notifications/:id", api.secured(&dismiss));
        router.get("/api/v1/bw/search", api.secured(&search));
        router.post("/api/v1/bw/queries/:id/execute", api.secured(&execute));
        router.post("/api/v1/bw/process-chains/:id/run", api.secured(&runChain));
        router.get("/api/v1/bw/search/models", api.secured(&searchModels));
        router.get("/api/v1/bw/data-flows/by-source/:id", api.secured(&flowsBySource));
        router.get("/api/v1/bw/queries/by-provider/:id", api.secured(&queriesByProvider));
        router.post("/api/v1/bw/query-executions", api.secured(&legacyExecute));
        router.get("/api/v1/bw/api-catalog", api.secured(&apiCatalog));
        router.get("/api/v1/bw/:set/:id/where-used", api.secured(&whereUsed));
        router.get("/api/v1/bw/:set/:id/lineage", api.secured(&lineage));
        router.get("/api/v1/bw/:set/:id/runs", api.secured(&runs));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Business Warehouse";
        j["queryRuntime"] = c.operations.runtimeKind;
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

    private void execute(ref ApiContext ctx) {
        ctx.send(c.operations.executeQuery(ctx.principal, ctx.param("id"), ctx.body_));
    }

    private void runChain(ref ApiContext ctx) {
        auto result = c.operations.runChain(ctx.principal, ctx.param("id"));
        auto steps = Json.emptyArray;
        foreach (ref s; result.steps) steps ~= toJson(s);
        auto j = toJson(result.run);
        j["steps"] = steps;
        ctx.send(j, 201);
    }

    private void whereUsed(ref ApiContext ctx) {
        ctx.send(c.operations.whereUsed(ctx.principal, ctx.param("set"), ctx.param("id")));
    }

    private void lineage(ref ApiContext ctx) {
        ctx.send(c.operations.lineage(ctx.principal, ctx.param("set"), ctx.param("id"),
            cast(int) bounded(ctx.query("depth"), 3, 1, 6)));
    }

    private void runs(ref ApiContext ctx) {
        if (!c.references.knows(ctx.param("set")))
            throw new NotFoundException("route", ctx.param("set"));
        auto items = Json.emptyArray;
        foreach (ref r; c.operations.runsOf(ctx.principal, ctx.param("id"), bounded(ctx.query("top"), 20, 1, 200)))
            items ~= toJson(r);
        ctx.send(collection(items));
    }

    /// First API: hits of the central search, flattened.
    private void searchModels(ref ApiContext ctx) @trusted {
        auto result = c.search.search(ctx.principal, ctx.query("q"), bounded(ctx.query("top"), 20, 1, 200));
        auto items = Json.emptyArray;
        foreach (g; result["groups"]) {
            foreach (hit; g["items"]) {
                auto item = hit.clone;
                item["objectType"] = g["entitySet"];
                items ~= item;
            }
        }
        ctx.send(collection(items));
    }

    private void flowsBySource(ref ApiContext ctx) {
        sendFiltered!DataFlow(ctx, "sourceId", ctx.param("id"));
    }

    private void queriesByProvider(ref ApiContext ctx) {
        sendFiltered!BwQuery(ctx, "providerId", ctx.param("id"));
    }

    private void legacyExecute(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        string id;
        if (body_.type == Json.Type.object && "queryId" in body_ && body_["queryId"].type == Json.Type.string)
            id = body_["queryId"].get!string;
        if (!id.length)
            throw new ValidationException([FieldError("queryId", "validation.required")]);
        ctx.send(c.operations.executeQuery(ctx.principal, id, body_));
    }

    private void apiCatalog(ref ApiContext ctx) {
        ListQuery q;
        q.top = 1000;
        q.orderBy = "technicalName";
        auto items = Json.emptyArray;
        foreach (ref a; c.useCase!ApiDefinition.list(ctx.principal, q).items)
            if (StatusPolicy.isUsable(a.status)) items ~= toJson(a);
        ctx.send(collection(items));
    }

    private void sendFiltered(T)(ref ApiContext ctx, string field, string value) {
        ListQuery q;
        q.top = 1000;
        q.filters[field] = value;
        auto items = Json.emptyArray;
        foreach (ref item; c.useCase!T.list(ctx.principal, q).items) items ~= toJson(item);
        ctx.send(collection(items));
    }

    private static Json collection(Json items) @trusted {
        auto j = Json.emptyObject;
        j["count"] = cast(long) items.length;
        j["resources"] = items;
        return j;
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
