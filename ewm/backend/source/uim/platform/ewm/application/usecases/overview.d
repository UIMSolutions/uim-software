/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.ewm.application.services;
import uim.platform.ewm.application.usecases.sop_readiness;
import uim.platform.ewm.domain;
import uim.platform.ewm.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Repositories the overview reads from (in addition to the planning sources).
struct OverviewSources {
    PlanningSources planning;
    IRepository!ResponsePlan responses;
    IRepository!Scenario scenarios;
}

/// Launchpad overview (planning cockpit): tile KPIs, attention items, forecast accuracy and the
/// consensus readiness of the open S&OP cycles.
class OverviewUseCase {
    private KpiSource[] tiles;
    private OverviewSources src;
    private SopReadinessUseCase readiness;
    private IClock clock;

    this(KpiSource[] tiles, OverviewSources src, SopReadinessUseCase readiness, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.readiness = readiness;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;

        auto tileArr = Json.emptyArray;
        foreach (t; tiles) {
            auto counts = t.statusCounts(actor);
            long total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; counts) {
                total += n;
                byStatus[status] = cast(long) n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = byStatus;
            tileArr ~= tile;
        }

        immutable today = clock.nowIso()[0 .. 10];
        auto demand = src.planning.demand.findAll(tenant);
        auto attention = Json.emptyObject;
        attention["demandAwaitingApproval"] = cast(long) demand.count!(d => d.status == PlanStatus.inReview);
        attention["capacityOverloads"] = cast(long) src.planning.supply.findAll(tenant)
            .count!(s => ConsensusGate.isOverloaded(s));
        attention["stockRisks"] = cast(long) src.planning.inventory.findAll(tenant)
            .count!(i => ConsensusGate.isStockRisk(i));
        attention["overdueOrders"] = cast(long) src.responses.findAll(tenant).count!(r => r.requestedDate.length
            && r.requestedDate < today && (r.status == ResponseStatus.open || r.status == ResponseStatus.simulated));
        attention["scenariosUnderReview"] = cast(long) src.scenarios.findAll(tenant)
            .count!(s => s.status == ScenarioStatus.underReview);
        attention["overdueWorkspaces"] = cast(long) src.planning.workspaces.findAll(tenant).count!(w => w.dueDate.length
            && w.dueDate < today && (w.status == WorkspaceStatus.open || w.status == WorkspaceStatus.inDiscussion));

        // Forecast accuracy of the active demand plans (weighted by consensus quantity).
        auto accuracy = Json.emptyObject;
        long plans;
        double weighted = 0, volume = 0, simple = 0;
        foreach (d; demand) {
            if (d.status == PlanStatus.archived) continue;
            plans++;
            simple += d.forecastAccuracy;
            weighted += d.forecastAccuracy * d.consensusQuantity;
            volume += d.consensusQuantity;
        }
        accuracy["demandPlans"] = plans;
        accuracy["consensusVolume"] = volume;
        accuracy["forecastAccuracy"] = volume > 0 ? weighted / volume : (plans ? simple / plans : 0.0);

        auto open = src.planning.cycles.findAll(tenant).filter!(c => c.status != SopStep.closed).array;
        open.sort!((a, b) => a.cyclePeriod < b.cyclePeriod);
        auto cycleArr = Json.emptyArray;
        foreach (c; open.length > 5 ? open[0 .. 5] : open) {
            auto j = Json.emptyObject;
            j["id"] = c.id;
            j["name"] = c.name;
            j["cyclePeriod"] = c.cyclePeriod;
            j["status"] = c.status.to!string;
            j["executiveMeeting"] = c.executiveMeeting;
            j["readiness"] = readinessView(readiness.evaluate(c), readiness.minCoverage);
            cycleArr ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;
        j["accuracy"] = accuracy;
        j["cycles"] = cycleArr;
        j["generatedAt"] = clock.nowIso();
        return j;
    }
}
