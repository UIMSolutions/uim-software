/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.usecases.overview;

import std.algorithm : count, filter;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.defense.application.services;
import uim.platform.defense.domain;
import uim.platform.defense.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Launchpad overview: tile KPIs and operational alerts.
class OverviewUseCase : IOverview {
    private KpiSource[] sources;
    private IRepository!ReadinessProfile readiness;
    private IRepository!MaintenanceTask maintenance;
    private IRepository!OfflineSyncRecord syncRecords;
    private IClock clock;

    this(KpiSource[] sources, IRepository!ReadinessProfile readiness, IRepository!MaintenanceTask maintenance,
        IRepository!OfflineSyncRecord syncRecords, IClock clock) {
        this.sources = sources;
        this.readiness = readiness;
        this.maintenance = maintenance;
        this.syncRecords = syncRecords;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        auto tiles = Json.emptyArray;
        foreach (src; sources) {
            auto counts = src.statusCounts(actor);
            size_t total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; counts) {
                total += n;
                byStatus[status] = cast(long) n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = src.entitySet;
            tile["icon"] = src.icon;
            tile["total"] = cast(long) total;
            tile["byStatus"] = byStatus;
            tiles ~= tile;
        }

        immutable today = clock.nowIso()[0 .. 10];
        auto alerts = Json.emptyObject;
        alerts["criticalReadiness"] = cast(long) readiness.findAll(actor.tenantId)
            .count!(r => r.status == ReadinessStatus.critical);
        alerts["overdueMaintenance"] = cast(long) maintenance.findAll(actor.tenantId)
            .count!(t => t.dueAt.length && t.dueAt < today
                && t.status != MaintenanceTaskStatus.completed && t.status != MaintenanceTaskStatus.cancelled);
        alerts["syncConflicts"] = cast(long) syncRecords.findAll(actor.tenantId)
            .count!(s => s.status == OfflineSyncStatus.conflict || s.status == OfflineSyncStatus.failed);

        auto j = Json.emptyObject;
        j["tiles"] = tiles;
        j["alerts"] = alerts;
        j["generatedAt"] = clock.nowIso();
        return j;
    }
}
