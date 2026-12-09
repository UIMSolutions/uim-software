/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.application.usecases.overview;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : to;
import vibe.data.json : Json;
import neko.services.mes.application.services;
import neko.services.mes.application.usecases.production_operations;
import neko.services.mes.domain;
import neko.services.mes.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Launchpad overview (shop floor monitor): tile KPIs, exceptions that need attention, today's output and
/// OEE, and the completion readiness of the next orders due.
class OverviewUseCase {
    private KpiSource[] tiles;
    private ProductionSources src;
    private ProductionOperationsUseCase operations;
    private IClock clock;

    this(KpiSource[] tiles, ProductionSources src, ProductionOperationsUseCase operations, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.operations = operations;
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

        immutable nowIso = clock.nowIso();
        immutable today = nowIso[0 .. 10];
        auto orders = src.orders.findAll(tenant);
        auto operationsList = src.operations.findAll(tenant);
        auto inspections = src.inspections.findAll(tenant);
        auto confirmations = src.confirmations.findAll(tenant);

        auto alerts = Json.emptyObject;
        alerts["overdueOrders"] = cast(long) orders.count!(o => o.plannedEnd.length && o.plannedEnd < today
            && [OrderStatus.created, OrderStatus.released, OrderStatus.inProcess, OrderStatus.onHold].canFind(o.status));
        alerts["ordersOnHold"] = cast(long) orders.count!(o => o.status == OrderStatus.onHold);
        alerts["activeOperations"] = cast(long) operationsList.count!(o => o.status == OperationStatus.active);
        alerts["inspectionsToDecide"] = cast(long) inspections.count!(q => q.status == InspectionStatus.recorded);
        alerts["openNonconformances"] = cast(long) src.nonconformances.findAll(tenant)
            .count!(n => n.status == NonconformanceStatus.open || n.status == NonconformanceStatus.underReview);
        alerts["batchesOnHold"] = cast(long) src.batches.findAll(tenant).count!(b => b.status == BatchStatus.qualityHold);
        alerts["openDowntimes"] = cast(long) src.downtimes.findAll(tenant).count!(d => d.status == DowntimeStatus.open);
        alerts["workCentersUnavailable"] = cast(long) src.workCenters.findAll(tenant)
            .count!(w => w.status == WorkCenterStatus.maintenance || w.status == WorkCenterStatus.blocked);

        // Today's output, first pass yield (inspections decided today) and OEE.
        auto performance = operations.performance(tenant, today);
        long decided, accepted;
        foreach (ref q; inspections) {
            if (q.decisionAt.length < 10 || q.decisionAt[0 .. 10] != today) continue;
            decided++;
            if (q.status == InspectionStatus.accepted && q.withinTolerance) accepted++;
        }
        performance["confirmationsToday"] = cast(long) confirmations.count!(c => c.status == ConfirmationStatus.posted
            && c.postedAt.length >= 10 && c.postedAt[0 .. 10] == today);
        performance["firstPassYield"] = decided ? 100.0 * accepted / decided : 100.0;
        performance["ordersInProcess"] = cast(long) orders.count!(o => o.status == OrderStatus.inProcess);
        performance["ordersCompletedToday"] = cast(long) orders.count!(o => o.actualEnd.length >= 10
            && o.actualEnd[0 .. 10] == today);

        auto due = orders.filter!(o => [OrderStatus.released, OrderStatus.inProcess, OrderStatus.onHold].canFind(o.status))
            .array;
        due.sort!((a, b) => a.plannedEnd != b.plannedEnd ? a.plannedEnd < b.plannedEnd : a.orderNumber < b.orderNumber);
        auto next = Json.emptyArray;
        foreach (o; due.length > 5 ? due[0 .. 5] : due) {
            auto j = Json.emptyObject;
            j["id"] = o.id;
            j["orderNumber"] = o.orderNumber;
            j["materialId"] = o.materialId;
            j["plannedQuantity"] = o.plannedQuantity;
            j["confirmedQuantity"] = o.confirmedQuantity;
            j["unit"] = o.unit;
            j["plannedEnd"] = o.plannedEnd;
            j["priority"] = o.priority.to!string;
            j["status"] = o.status.to!string;
            j["readiness"] = readinessView(operations.evaluate(o), operations.settings.underdeliveryTolerance);
            next ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = alerts;
        j["performance"] = performance;
        j["orders"] = next;
        j["generatedAt"] = nowIso;
        return j;
    }
}
