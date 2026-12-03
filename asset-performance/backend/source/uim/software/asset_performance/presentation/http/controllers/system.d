/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.controllers.system;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.infrastructure.configuration;
import uim.software.asset_performance.infrastructure.monitoring;
import uim.software.asset_performance.presentation.http.messages;
import uim.software.asset_performance.presentation.http.support;
import uim.software.asset_performance.presentation.http.middleware;
import uim.software.asset_performance.presentation.http.openapi;

@safe:

/// Health, metrics, API help and OpenAPI document.
class SystemController {
    private IDocumentStorage storage;
    private Metrics metrics;
    private AuthMiddleware auth;
    private const AppConfig config;

    this(IDocumentStorage storage, Metrics metrics, AuthMiddleware auth, in AppConfig config) {
        this.storage = storage;
        this.metrics = metrics;
        this.auth = auth;
        this.config = config;
    }

    void registerRoutes(URLRouter router) {
        router.get("/health", &health);
        router.get("/api/v1/health", &health);
        router.get("/api/v1/system/metrics", &metricsInfo);
        router.get("/api/v1/help", &help);
        router.get("/api/v1/openapi.json", &openapi);
    }

    /// Unauthenticated liveness/readiness probe.
    void health(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        immutable up = storage.ping();
        auto j = Json.emptyObject;
        j["status"] = up ? "UP" : "DEGRADED";
        j["service"] = config.serviceName;
        j["version"] = config.serviceVersion;
        j["storage"] = Json(["kind": Json(storage.kind), "up": Json(up)]);
        writeJson(res, j, up ? 200 : 503);
    }

    void metricsInfo(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            if (!AccessPolicy.allows(p, Permission.administer)) throw new AuthorizationException();
            auto j = metrics.toJson();
            j["storage"] = storage.kind;
            j["authMode"] = config.auth.mode;
            writeJson(res, j);
        });
    }

    /// Machine-readable help: API areas and documentation links, localized.
    void help(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        immutable de = languageOf(req) == "de";
        auto topics = Json.emptyArray;
        void topic(string id, string path, string en, string ger) {
            topics ~= Json(["id": Json(id), "path": Json(path), "description": Json(de ? ger : en)]);
        }
        topic("auth", "/api/v1/auth", "Log on, session refresh, profile and password change.",
            "Anmeldung, Sitzungsverlängerung, Profil und Kennwortänderung.");
        topic("iam", "/api/v1/iam", "Users and roles (APM.Display, APM.Edit, APM.Admin).",
            "Benutzer und Rollen (APM.Display, APM.Edit, APM.Admin).");
        topic("assets", "/api/v1/asset-performance", "Equipment, models, locations, failure modes, assessments, instructions, functions and indicators.",
            "Equipment, Modelle, Standorte, Fehlerarten, Bewertungen, Anweisungen, Funktionen und Indikatoren.");
        topic("query", "?$search=&$top=&$skip=&$orderby=field desc&<field>=<value>", "List endpoints support search, paging, sorting and field filters.",
            "Listen unterstützen Suche, Blättern, Sortierung und Feldfilter.");
        topic("openapi", "/api/v1/openapi.json", "OpenAPI 3 description of all endpoints.", "OpenAPI-3-Beschreibung aller Endpunkte.");
        writeJson(res, Json(["service": Json(config.serviceName), "version": Json(config.serviceVersion), "topics": topics]));
    }

    void openapi(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        writeJson(res, buildOpenApi(config.serviceVersion));
    }
}
