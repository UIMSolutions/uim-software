/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.gtt.application.services;
import uim.platform.gtt.application.usecases.tracking_operations : TrackingSources;
import uim.platform.gtt.domain;
import uim.platform.gtt.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// A situation that needs attention: launchpad card and attention tab of the notification center.
/// `entitySet`, `status` and `filter` (field=value) name the list report it opens.
struct Attention {
    string key;
    string entitySet;
    string status;
    string filter;
    string severity;    /// Error | Warning | Information (Fiori message types)
    string icon;        /// SAP icon
}

/// Situations in order of severity.
static immutable Attention[] attentionCatalog = [
    Attention("shipmentExceptions", "shipments", "exception", "", "Error", "sap-icon://alert"),
    Attention("deliveryExceptions", "deliveries", "exception", "", "Error", "sap-icon://alert"),
    Attention("processExceptions", "tracked-processes", "exception", "", "Error", "sap-icon://process"),
    Attention("overdueShipments", "shipments", "", "overdue=true", "Warning", "sap-icon://lateness"),
    Attention("overdueDeliveries", "deliveries", "", "overdue=true", "Warning", "sap-icon://lateness"),
    Attention("overduePurchaseOrders", "purchase-orders", "", "overdue=true", "Warning", "sap-icon://cart"),
    Attention("overdueSalesOrders", "sales-orders", "", "overdue=true", "Warning", "sap-icon://sales-order"),
    Attention("unmatchedEvents", "tracking-events", "error", "", "Warning", "sap-icon://chain-link"),
    Attention("draftModels", "tracking-models", "draft", "", "Information", "sap-icon://org-chart"),
];

/// Control tower overview: tile KPIs, situations that need attention, punctuality, shipments by transport mode,
/// next arrivals and carrier performance.
class OverviewUseCase {
    private KpiSource[] tiles;
    private TrackingSources src;
    private IClock clock;

    this(KpiSource[] tiles, TrackingSources src, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        immutable now = clock.nowUnix();

        auto tileArr = Json.emptyArray;
        foreach (t; tiles) {
            long total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; t.statusCounts(actor)) {
                if (status.length) byStatus[status] = cast(long) n;
                total += n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = byStatus;
            tileArr ~= tile;
        }

        auto shipments = src.shipments.findAll(tenant);
        auto processes = src.processes.findAll(tenant);
        auto events = src.events.findAll(tenant);
        auto active = shipments.filter!((ref s) => !TrackingEngine.arrived(s)).array;
        auto running = processes.filter!((ref p) => !StatusPolicy.isTerminal(p.status)).array;

        // Punctuality per carrier: shipments with a planned and an actual arrival.
        struct Performance { long total, onTime; }
        Performance[string] carriers;
        Performance all;
        foreach (ref s; shipments) {
            immutable due = TrackingEngine.dueUnix(s.plannedArrival), arrival = isoToUnix(s.actualArrival);
            if (due == long.min || arrival == long.min) continue;
            immutable punctual = arrival <= due;
            carriers.require(s.carrierName);
            carriers[s.carrierName].total++;
            all.total++;
            if (punctual) {
                carriers[s.carrierName].onTime++;
                all.onTime++;
            }
        }

        long eventsDay;
        foreach (ref e; events) {
            immutable t = isoToUnix(e.eventTimestamp);
            if (t >= now - 86_400 && t <= now) eventsDay++;
        }

        auto metrics = Json.emptyObject;
        metrics["activeShipments"] = cast(long) active.length;
        metrics["inTransit"] = cast(long) active.count!((ref s) => s.status == ShipmentStatus.inTransit);
        metrics["onTimeRate"] = all.total ? 100.0 * all.onTime / all.total : 100.0;
        metrics["arrivedShipments"] = all.total;
        metrics["openDeliveries"] = openCount!Delivery(tenant);
        metrics["openOrders"] = openCount!PurchaseOrder(tenant) + openCount!SalesOrder(tenant);
        metrics["activeProcesses"] = cast(long) running.length;
        double sum = 0;
        foreach (ref p; running) sum += p.completionPercent;
        metrics["averageCompletion"] = running.length ? sum / running.length : 0.0;
        metrics["eventsLast24h"] = eventsDay;

        auto modes = Json.emptyArray;
        foreach (m; EnumMembers!TransportMode)
            modes ~= Json(["transportMode": Json(m.to!string), "count": Json(cast(long) active.count!((ref s) => s.transportMode == m))]);

        string[string] places;
        foreach (l; src.locations.findAll(tenant)) places[l.id] = l.name;
        active.sort!((a, b) => (a.plannedArrival.length ? a.plannedArrival : "~") < (b.plannedArrival.length ? b.plannedArrival : "~"));
        auto arrivals = Json.emptyArray;
        foreach (ref s; active.length > 6 ? active[0 .. 6] : active) {
            auto j = Json.emptyObject;
            j["id"] = s.id;
            j["shipmentNumber"] = s.shipmentNumber;
            j["name"] = s.name;
            j["carrierName"] = s.carrierName;
            j["status"] = s.status.to!string;
            j["plannedArrival"] = s.plannedArrival;
            j["overdue"] = TrackingEngine.isOverdue(s, now);
            j["destination"] = places.get(s.destinationLocationId, s.destinationLocationId);
            arrivals ~= j;
        }

        auto names = (() @trusted => carriers.keys)();
        names.sort!((a, b) => carriers[a].total != carriers[b].total ? carriers[a].total > carriers[b].total : a < b);
        auto carrierList = Json.emptyArray;
        foreach (name; names.length > 5 ? names[0 .. 5] : names)
            carrierList ~= Json(["carrierName": Json(name), "shipments": Json(carriers[name].total),
                "onTimeRate": Json(100.0 * carriers[name].onTime / carriers[name].total)]);

        auto attention = Json.emptyObject;
        attention["shipmentExceptions"] = cast(long) active.count!((ref s) => s.status == ShipmentStatus.exception);
        attention["deliveryExceptions"] = cast(long) src.deliveries.findAll(tenant).count!((ref d) => d.status == DeliveryStatus.exception);
        attention["processExceptions"] = cast(long) running.count!((ref p) => p.status == ProcessStatus.exception);
        attention["overdueShipments"] = overdueCount!Shipment(tenant);
        attention["overdueDeliveries"] = overdueCount!Delivery(tenant);
        attention["overduePurchaseOrders"] = overdueCount!PurchaseOrder(tenant);
        attention["overdueSalesOrders"] = overdueCount!SalesOrder(tenant);
        attention["unmatchedEvents"] = cast(long) events.count!((ref e) => e.status == EventStatus.error);
        attention["draftModels"] = cast(long) src.models.findAll(tenant).count!((ref m) => m.status == ModelStatus.draft);

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;
        j["metrics"] = metrics;
        j["modes"] = modes;
        j["arrivals"] = arrivals;
        j["carriers"] = carrierList;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    /// Situations with a count (informational ones left out), most severe first: attention part of the
    /// notification center.
    Json attention(const ref Principal actor) {
        auto counts = overview(actor)["alerts"];
        auto items = Json.emptyArray;
        long total;
        foreach (a; attentionCatalog) {
            immutable n = counts[a.key].get!long;
            if (n <= 0 || a.severity == "Information") continue;
            auto j = Json.emptyObject;
            j["key"] = a.key;
            j["count"] = n;
            j["severity"] = a.severity;
            j["icon"] = a.icon;
            j["entitySet"] = a.entitySet;
            j["status"] = a.status;
            j["filter"] = a.filter;
            items ~= j;
            total += n;
        }
        auto j = Json.emptyObject;
        j["total"] = total;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    private long openCount(T)(TenantId tenant) {
        return cast(long) src.of!T.findAll(tenant).count!((ref d) => !TrackingEngine.arrived(d));
    }

    /// Counts the stored flag, so that the number equals the filtered list it opens.
    private long overdueCount(T)(TenantId tenant) {
        return cast(long) src.of!T.findAll(tenant).count!((ref d) => d.overdue);
    }
}
