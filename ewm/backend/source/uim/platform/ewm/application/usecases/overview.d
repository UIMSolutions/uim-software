/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.usecases.overview;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.ewm.application.services;
import uim.platform.ewm.application.usecases.warehouse_operations;
import uim.platform.ewm.domain;
import uim.platform.ewm.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Launchpad overview (warehouse monitor): tile KPIs, exceptions that need attention, bin occupancy,
/// today's task throughput and the goods issue readiness of the next outbound deliveries.
class OverviewUseCase {
    private KpiSource[] tiles;
    private WarehouseSources src;
    private WarehouseOperationsUseCase operations;
    private IClock clock;

    this(KpiSource[] tiles, WarehouseSources src, WarehouseOperationsUseCase operations, IClock clock) {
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
        immutable in30Days = clock.iso(clock.nowUnix() + 30 * 86_400)[0 .. 10];
        auto tasks = src.tasks.findAll(tenant);
        auto stock = src.stock.findAll(tenant);
        auto bins = src.bins.findAll(tenant);

        auto alerts = Json.emptyObject;
        alerts["openTasks"] = cast(long) tasks.count!(t => t.status == TaskStatus.open || t.status == TaskStatus.inProcess);
        alerts["overdueInbound"] = cast(long) src.inbound.findAll(tenant).count!(d => d.expectedDate.length
            && d.expectedDate < today && [InboundStatus.planned, InboundStatus.arrived, InboundStatus.unloading].canFind(d.status));
        alerts["overdueOutbound"] = cast(long) src.outbound.findAll(tenant).count!(d => d.plannedGoodsIssueDate.length
            && d.plannedGoodsIssueDate < today && d.status != OutboundStatus.goodsIssued && d.status != OutboundStatus.cancelled);
        alerts["blockedBins"] = cast(long) bins.count!(b => b.status != BinStatus.available);
        alerts["restrictedStock"] = cast(long) stock.count!(s => s.status == StockStatus.qualityInspection
            || s.status == StockStatus.blocked);
        alerts["expiringStock"] = cast(long) stock.count!(s => s.bestBeforeDate.length && s.bestBeforeDate <= in30Days);
        alerts["countsToPost"] = cast(long) src.counts.findAll(tenant).count!(c => c.status == CountStatus.counted);
        alerts["resourcesUnavailable"] = cast(long) src.resources.findAll(tenant)
            .count!(r => r.status == ResourceStatus.offline || r.status == ResourceStatus.maintenance);

        // Bin occupancy (storage bins only: staging areas and doors are transit zones).
        auto utilization = Json.emptyObject;
        long storageBins, occupied;
        double quantity = 0;
        foreach (ref b; bins) {
            if (b.category == BinCategory.staging || b.category == BinCategory.door) continue;
            storageBins++;
            if (StockLedger.binQuantity(stock, b.id) > 0) occupied++;
        }
        foreach (ref s; stock) quantity += s.quantity;
        utilization["storageBins"] = storageBins;
        utilization["occupiedBins"] = occupied;
        utilization["occupancy"] = storageBins ? 100.0 * occupied / storageBins : 0.0;
        utilization["quants"] = cast(long) stock.length;
        utilization["stockQuantity"] = quantity;
        utilization["tasksConfirmedToday"] = cast(long) tasks.count!(t => t.status == TaskStatus.confirmed
            && t.confirmedAt.length >= 10 && t.confirmedAt[0 .. 10] == today);

        auto due = src.outbound.findAll(tenant)
            .filter!(d => d.status != OutboundStatus.goodsIssued && d.status != OutboundStatus.cancelled).array;
        due.sort!((a, b) => a.plannedGoodsIssueDate != b.plannedGoodsIssueDate
            ? a.plannedGoodsIssueDate < b.plannedGoodsIssueDate : a.deliveryNumber < b.deliveryNumber);
        auto deliveries = Json.emptyArray;
        foreach (d; due.length > 5 ? due[0 .. 5] : due) {
            auto j = Json.emptyObject;
            j["id"] = d.id;
            j["deliveryNumber"] = d.deliveryNumber;
            j["customer"] = d.customer;
            j["plannedGoodsIssueDate"] = d.plannedGoodsIssueDate;
            j["status"] = d.status.to!string;
            j["readiness"] = readinessView(operations.evaluate(d), operations.settings.allowPartialGoodsIssue);
            deliveries ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = alerts;
        j["utilization"] = utilization;
        j["deliveries"] = deliveries;
        j["generatedAt"] = nowIso;
        return j;
    }
}
