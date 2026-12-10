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

/// Health, metrics, metadata, OpenAPI, SOC overview, notification center, central search, ingestion and the
/// security operations:
///   GET  /api/v1/siem/overview                             KPIs, attention, SOC metrics, trend, top alerts
///   GET  /api/v1/siem/notifications?top=&unread=           inbox of the user plus the attention items
///   POST /api/v1/siem/notifications/:id/read               mark one read
///   POST /api/v1/siem/notifications/read-all               mark all read
///   DELETE /api/v1/siem/notifications/:id                  dismiss one
///   DELETE /api/v1/siem/notifications                      dismiss all
///   GET  /api/v1/siem/search?q=&top=                       central search over all entity sets
///   POST /api/v1/siem/ingest                               batch of security events → correlation
///   POST /api/v1/siem/alerts/:id/assign                    {assignee} (empty: me)
///   POST /api/v1/siem/alerts/escalate                      {alertIds, incidentId?, title?, ...} → incident
///   GET  /api/v1/siem/incidents/:id/timeline               phases, alerts and events of an incident
///   GET  /api/v1/siem/assets/:id/risk                      risk view of an asset
///   POST /api/v1/siem/correlation-rules/:id/test           dry run against the stored events
///   GET  /api/v1/siem/threat-indicators/:id/sightings      retro hunt of an indicator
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
        router.post("/api/v1/siem/notifications/read-all", api.secured(&readAll));
        router.post("/api/v1/siem/notifications/:id/read", api.secured(&read));
        router.delete_("/api/v1/siem/notifications", api.secured(&dismissAll));
        router.delete_("/api/v1/siem/notifications/:id", api.secured(&dismiss));
        router.get("/api/v1/siem/search", api.secured(&search));
        router.post("/api/v1/siem/ingest", api.secured(&ingest));
        router.post("/api/v1/siem/alerts/escalate", api.secured(&escalate));
        router.post("/api/v1/siem/alerts/:id/assign", api.secured(&assign));
        router.get("/api/v1/siem/incidents/:id/timeline", api.secured(&timeline));
        router.get("/api/v1/siem/assets/:id/risk", api.secured(&assetRisk));
        router.post("/api/v1/siem/correlation-rules/:id/test", api.secured(&testRule));
        router.get("/api/v1/siem/threat-indicators/:id/sightings", api.secured(&sightings));
    }

    private void health(ref ApiContext ctx) {
        auto healthy = c.store.healthy();
        auto j = Json.emptyObject;
        j["service"] = "Security Information and Event Management";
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

    private void assign(ref ApiContext ctx) {
        auto body_ = ctx.body_;
        string assignee;
        if (body_.type == Json.Type.object && "assignee" in body_ && body_["assignee"].type == Json.Type.string)
            assignee = body_["assignee"].get!string;
        auto alert = c.operations.assign(ctx.principal, ctx.param("id"), assignee);
        ctx.send(toJson(alert));
    }

    private void escalate(ref ApiContext ctx) {
        auto incident = c.operations.escalate(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/siem/incidents/" ~ incident.id;
        ctx.send(toJson(incident), 201);
    }

    private void timeline(ref ApiContext ctx) {
        ctx.send(c.operations.incidentTimeline(ctx.principal, ctx.param("id")));
    }

    private void assetRisk(ref ApiContext ctx) {
        ctx.send(c.operations.assetRisk(ctx.principal, ctx.param("id")));
    }

    private void testRule(ref ApiContext ctx) {
        ctx.send(c.operations.testRule(ctx.principal, ctx.param("id")));
    }

    private void sightings(ref ApiContext ctx) {
        ctx.send(c.operations.indicatorSightings(ctx.principal, ctx.param("id")));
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
