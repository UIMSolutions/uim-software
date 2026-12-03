/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.controllers.overview;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application;
import uim.software.asset_performance.infrastructure.monitoring;
import uim.software.asset_performance.infrastructure.serialization;
import uim.software.asset_performance.presentation.http.support;
import uim.software.asset_performance.presentation.http.middleware;
import uim.software.asset_performance.presentation.http.controllers.entity : apiBase;

@safe:

/// KPIs, recent events and demo seeding.
class OverviewController {
    private IOverview overview;
    private SeedDemoUseCase seeder;
    private Metrics metrics;
    private AuthMiddleware auth;

    this(IOverview overview, SeedDemoUseCase seeder, Metrics metrics, AuthMiddleware auth) {
        this.overview = overview;
        this.seeder = seeder;
        this.metrics = metrics;
        this.auth = auth;
    }

    void registerRoutes(URLRouter router) {
        router.get(apiBase ~ "/overview", &kpis);
        router.get(apiBase ~ "/events", &events);
        router.post(apiBase ~ "/demo/seed", &seed);
    }

    void kpis(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto o = overview.overview(auth.authenticate(req));
            auto j = Json.emptyObject;
            j["counts"] = map(o.counts);
            j["equipmentByCriticality"] = map(o.equipmentByCriticality);
            j["equipmentByStatus"] = map(o.equipmentByStatus);
            j["indicatorsByStatus"] = map(o.indicatorsByStatus);
            j["failureModesByRisk"] = map(o.failureModesByRisk);
            j["openAssessments"] = o.openAssessments;
            j["overdueCount"] = o.overdueMaintenance.length;
            j["criticalIndicators"] = toJsonArray(o.criticalIndicators);
            j["topRisks"] = toJsonArray(o.topRisks);
            j["overdueMaintenance"] = toJsonArray(o.overdueMaintenance);
            j["upcomingMaintenance"] = toJsonArray(o.upcomingMaintenance);
            j["reviewsDue"] = toJsonArray(o.reviewsDue);
            writeJson(res, j);
        });
    }

    void events(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto p = auth.authenticate(req);
            if (!AccessPolicy.allows(p, Permission.read)) throw new AuthorizationException();
            auto a = Json.emptyArray;
            foreach (ref e; metrics.recentEvents(p.tenant)) a ~= toJson(e);
            writeJson(res, Json(["resources": a]));
        });
    }

    void seed(scope HTTPServerRequest req, scope HTTPServerResponse res) {
        guarded(req, res, () {
            auto r = seeder.seed(auth.authenticate(req));
            writeJson(res, Json(["inserted": Json(r.inserted), "skipped": Json(r.skipped)]));
        });
    }

    private static Json map(in size_t[string] m) {
        auto j = Json.emptyObject;
        foreach (k, v; m) j[k] = v;
        return j;
    }
}
