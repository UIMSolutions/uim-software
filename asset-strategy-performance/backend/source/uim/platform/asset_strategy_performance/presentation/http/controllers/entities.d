/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.controllers.entities;

import std.array : split;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports.usecases;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;

@safe:

enum string apiBase = "/api/v1/asset-strategy-performance";

/// REST resource of a business entity:
///   GET    /api/v1/asset-strategy-performance/<set>?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=
///   GET    /api/v1/asset-strategy-performance/<set>/:id
///   POST   /api/v1/asset-strategy-performance/<set>
///   PUT    /api/v1/asset-strategy-performance/<set>/:id   (PATCH is an alias; both apply the fields present)
///   DELETE /api/v1/asset-strategy-performance/<set>/:id
class EntityController(T) if (isEntity!T) {
    private IManageEntities!T useCase;

    this(IManageEntities!T useCase) {
        this.useCase = useCase;
    }

    void registerRoutes(URLRouter router, ApiPipeline api) {
        enum path = apiBase ~ "/" ~ T.entitySet;
        router.get(path, api.secured(&list));
        router.get(path ~ "/:id", api.secured(&getOne));
        router.post(path, api.secured(&create));
        router.put(path ~ "/:id", api.secured(&update));
        router.patch(path ~ "/:id", api.secured(&update));
        router.delete_(path ~ "/:id", api.secured(&remove));
    }

    private void list(ref ApiContext ctx) {
        auto page = useCase.list(ctx.principal, parseQuery(ctx));
        auto arr = Json.emptyArray;
        foreach (ref item; page.items) arr ~= toJson(item);
        auto j = Json.emptyObject;
        j["count"] = cast(long) page.items.length;
        j["total"] = cast(long) page.total;
        j["resources"] = arr;
        ctx.send(j);
    }

    private void getOne(ref ApiContext ctx) {
        auto item = useCase.get(ctx.principal, ctx.param("id"));
        ctx.send(toJson(item));
    }

    private void create(ref ApiContext ctx) {
        auto item = useCase.create(ctx.principal, ctx.body_);
        ctx.res.headers["Location"] = apiBase ~ "/" ~ T.entitySet ~ "/" ~ item.id;
        ctx.send(toJson(item), 201);
    }

    private void update(ref ApiContext ctx) {
        auto item = useCase.update(ctx.principal, ctx.param("id"), ctx.body_);
        ctx.send(toJson(item));
    }

    private void remove(ref ApiContext ctx) {
        useCase.remove(ctx.principal, ctx.param("id"));
        ctx.noContent();
    }

    private static ListQuery parseQuery(ref ApiContext ctx) {
        ListQuery q;
        q.search = ctx.query("search", ctx.query("$search"));
        q.status = ctx.query("status");
        auto order = ctx.query("orderby", ctx.query("$orderby")).strip;
        if (order.length) {
            auto parts = order.split(" ");
            q.orderBy = parts[0];
            q.descending = parts.length > 1 && parts[$ - 1].toLower == "desc";
        }
        try {
            auto top = ctx.query("top", ctx.query("$top"));
            auto skip = ctx.query("skip", ctx.query("$skip"));
            if (top.length) q.top = top.to!size_t > 1000 ? 1000 : top.to!size_t;
            if (skip.length) q.skip = skip.to!size_t;
        } catch (ConvException) {
            throw new ValidationException([FieldError("$top", "validation.type")]);
        }
        enum reserved = ["search", "$search", "status", "orderby", "$orderby", "top", "$top", "skip", "$skip",
            "lang", "sap-language"];
        foreach (key, value; ctx.req.query.byKeyValue) {
            bool skipKey;
            foreach (r; reserved) if (r == key) skipKey = true;
            if (!skipKey && hasField!T(key)) q.filters[key] = value;
        }
        return q;
    }
}
