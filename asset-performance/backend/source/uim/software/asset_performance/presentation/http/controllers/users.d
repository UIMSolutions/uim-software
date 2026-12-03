/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.controllers.users;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application;
import uim.software.asset_performance.infrastructure.serialization;
import uim.software.asset_performance.presentation.http.messages;
import uim.software.asset_performance.presentation.http.support;
import uim.software.asset_performance.presentation.http.middleware;

@safe:

/// Identity & access management: /api/v1/iam/users, /api/v1/iam/roles
class UsersController {
    enum base = "/api/v1/iam/users";
    private IManageUsers uc;
    private AuthMiddleware auth;

    this(IManageUsers uc, AuthMiddleware auth) {
        this.uc = uc;
        this.auth = auth;
    }

    void registerRoutes(URLRouter router) {
        router.get("/api/v1/iam/roles", &roles);
        router.get(base, &list);
        router.post(base, &create);
        router.get(base ~ "/:id", &read);
        router.put(base ~ "/:id", &update);
        router.delete_(base ~ "/:id", &remove);
        router.post(base ~ "/:id/password", &resetPassword);
    }

    void roles(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auth.authenticate(req);
            immutable de = languageOf(req) == "de";
            auto a = Json.emptyArray;
            void add(Role r, string en, string ger) {
                a ~= Json(["id": Json(cast(string) r), "description": Json(de ? ger : en)]);
            }
            add(Role.display, "Display asset performance data", "Asset-Performance-Daten anzeigen");
            add(Role.edit, "Create, change and delete asset performance data", "Asset-Performance-Daten anlegen, ändern und löschen");
            add(Role.admin, "Administer users, roles and demo data", "Benutzer, Rollen und Demodaten verwalten");
            writeJson(res, Json(["resources": a]));
        });
    }

    void list(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto users = uc.list(auth.authenticate(req));
            writeJson(res, Json(["count": Json(users.length), "resources": toJsonArray(users)]));
        });
    }

    void read(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () { writeJson(res, toJson(uc.get(auth.authenticate(req), req.params["id"]))); });
    }

    void create(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            auto j = jsonBody(req);
            string[] errors;
            auto dto = fromJson!UserDto(j, UserDto.init, errors, ["id", "tenantId", "lastLoginAt", "createdAt", "modifiedAt"]);
            if (errors.length) throw new ValidationException(errors);
            auto created = uc.create(p, dto, j["password"].opt!string(""));
            res.headers["Location"] = base ~ "/" ~ created.id;
            writeJson(res, toJson(created), 201);
        });
    }

    void update(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            auto existing = uc.get(p, req.params["id"]);
            string[] errors;
            auto dto = fromJson!UserDto(jsonBody(req), existing, errors,
                ["id", "tenantId", "username", "lastLoginAt", "createdAt", "modifiedAt"]);
            if (errors.length) throw new ValidationException(errors);
            writeJson(res, toJson(uc.update(p, dto)));
        });
    }

    void resetPassword(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            uc.resetPassword(p, req.params["id"], jsonBody(req)["password"].opt!string(""));
            res.statusCode = 204;
            res.writeVoidBody();
        });
    }

    void remove(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            uc.remove(auth.authenticate(req), req.params["id"]);
            res.statusCode = 204;
            res.writeVoidBody();
        });
    }
}
