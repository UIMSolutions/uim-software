/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.http.controllers.tenants;

import std.conv : to;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.eam.application;
import uim.platform.eam.domain;
import uim.platform.eam.presentation.http.pipeline;

@safe:

/// Platform administration of the multi-tenant service (scope Platform, provider tenant):
///   GET/POST /api/v1/platform/tenants, GET/PUT/PATCH/DELETE /api/v1/platform/tenants/:id
/// SAP BTP SaaS provisioning callbacks (the saas-registry calls them with a Platform-scoped token):
///   PUT /callback/v1.0/tenants/:id  (subscribe → { tenantId, subscribedSubdomain }, returns the tenant URL)
///   DELETE /callback/v1.0/tenants/:id  (unsubscribe)
///   GET /callback/v1.0/dependencies
class TenantController {
    private ManageTenantsUseCase tenants;

    this(ManageTenantsUseCase tenants) {
        this.tenants = tenants;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        router.get("/api/v1/platform/tenants", api.secured(&list));
        router.post("/api/v1/platform/tenants", api.secured(&create));
        router.get("/api/v1/platform/tenants/:id", api.secured(&getOne));
        router.put("/api/v1/platform/tenants/:id", api.secured(&update));
        router.patch("/api/v1/platform/tenants/:id", api.secured(&update));
        router.delete_("/api/v1/platform/tenants/:id", api.secured(&remove));
        router.put("/callback/v1.0/tenants/:id", api.secured(&subscribe));
        router.delete_("/callback/v1.0/tenants/:id", api.secured(&unsubscribe));
        router.get("/callback/v1.0/dependencies", api.secured(&dependencies));
    }

    private void list(ref ApiContext ctx) {
        auto arr = Json.emptyArray;
        foreach (ref t; tenants.list(ctx.principal)) arr ~= view(t);
        ctx.send(Json(["count": Json(cast(long) arr.length), "resources": arr]));
    }

    private void getOne(ref ApiContext ctx) {
        auto t = tenants.get(ctx.principal, ctx.param("id"));
        ctx.send(view(t));
    }

    private void create(ref ApiContext ctx) {
        auto t = tenants.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = "/api/v1/platform/tenants/" ~ t.id;
        ctx.send(view(t), 201);
    }

    private void update(ref ApiContext ctx) {
        auto t = tenants.update(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(view(t));
    }

    private void remove(ref ApiContext ctx) {
        tenants.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    /// Subscription: answers with the URL of the consumer's application (approuter TENANT_HOST_PATTERN).
    private void subscribe(ref ApiContext ctx) @trusted {
        auto body_ = ctx.body_;
        string text(string key) {
            auto p = key in body_;
            return p !is null && p.type == Json.Type.string ? p.get!string : "";
        }
        auto subdomain = text("subscribedSubdomain");
        // the SaaS payload carries no display name: a new tenant is named after its subdomain, a known one keeps its name
        auto t = tenants.subscribe(ctx.principal, ctx.param("id"), subdomain, "");
        auto host = ctx.req.headers.get("X-Forwarded-Host", ctx.req.host);
        // <subdomain>-<approuter host>: matches TENANT_HOST_PATTERN "^(.*)-<approuter host>"
        ctx.res.contentType = "text/plain; charset=UTF-8";
        ctx.res.writeBody("https://" ~ (t.subdomain.length ? t.subdomain ~ "-" : "") ~ host);
    }

    private void unsubscribe(ref ApiContext ctx) {
        tenants.unsubscribe(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private void dependencies(ref ApiContext ctx) {
        requirePlatform(ctx.principal, tenants.settings);
        ctx.send(Json.emptyArray);
    }

    private Json view(const ref Tenant t) {
        auto j = Json.emptyObject;
        j["id"] = t.id;
        j["name"] = t.name;
        j["subdomain"] = t.subdomain;
        j["contactEmail"] = t.contactEmail;
        j["status"] = t.status.to!string;
        j["source"] = t.source;
        j["provider"] = t.id == tenants.settings.providerTenant;
        j["userCount"] = cast(long) tenants.userCount(t.id);
        j["createdAt"] = t.createdAt;
        j["modifiedAt"] = t.modifiedAt;
        return j;
    }
}
