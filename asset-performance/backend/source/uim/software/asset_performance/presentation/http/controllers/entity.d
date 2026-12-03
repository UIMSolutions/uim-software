/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.controllers.entity;

import std.traits : FieldNameTuple;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application;
import uim.software.asset_performance.infrastructure.serialization;
import uim.software.asset_performance.presentation.http.support;
import uim.software.asset_performance.presentation.http.middleware;

@safe:

enum apiBase = "/api/v1/asset-performance";

/// Fields clients may never set: tenancy, audit trail and derived values.
string[] readOnlyKeys(T)() {
    string[] keys = ["tenantId", "createdBy", "createdAt", "modifiedBy", "modifiedAt"];
    static if (is(T == FailureMode)) keys ~= "riskClass";
    static if (is(T == Indicator)) keys ~= "status";
    return keys;
}

string[] fieldKeys(T)() {
    string[] keys;
    static foreach (name; FieldNameTuple!T) keys ~= fieldKey(name);
    return keys;
}

/// REST resource for one business entity:
/// GET/POST {base}, GET/PUT/PATCH/DELETE {base}/:id
class EntityController(T) {
    enum base = apiBase ~ "/" ~ T.collection;

    private IManageEntity!T uc;
    private AuthMiddleware auth;

    this(IManageEntity!T uc, AuthMiddleware auth) {
        this.uc = uc;
        this.auth = auth;
    }

    void registerRoutes(URLRouter router) {
        router.get(base, &list);
        router.post(base, &create);
        router.get(base ~ "/:id", &read);
        router.put(base ~ "/:id", &update);
        router.patch(base ~ "/:id", &update);
        router.delete_(base ~ "/:id", &remove);
    }

    void list(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            auto o = queryOptions(req, fieldKeys!T);
            auto page = uc.query(p, o);
            auto body = Json.emptyObject;
            body["count"] = page.total;
            body["skip"] = o.skip;
            body["top"] = o.top;
            body["resources"] = toJsonArray(page.items);
            writeJson(res, body);
        });
    }

    void read(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            writeJson(res, toJson(uc.get(p, req.params["id"])));
        });
    }

    void create(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            string[] errors;
            auto e = fromJson!T(jsonBody(req), T.init, errors, readOnlyKeys!T);
            if (errors.length) throw new ValidationException(errors);
            auto created = uc.create(p, e);
            res.headers["Location"] = base ~ "/" ~ created.id;
            writeJson(res, toJson(created), 201);
        });
    }

    /// PUT and PATCH both merge the given fields into the stored object.
    void update(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            auto id = req.params["id"];
            auto existing = uc.get(p, id);
            string[] errors;
            auto merged = fromJson!T(jsonBody(req), existing, errors, readOnlyKeys!T ~ "id");
            if (errors.length) throw new ValidationException(errors);
            merged.id = id;
            writeJson(res, toJson(uc.update(p, merged)));
        });
    }

    void remove(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            uc.remove(p, req.params["id"]);
            res.statusCode = 204;
            res.writeVoidBody();
        });
    }
}
