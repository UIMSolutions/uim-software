/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.usecases.overview;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : to;
import std.math : isNaN, round;
import vibe.data.json : Json;
import uim.platform.eam.application.services;
import uim.platform.eam.application.usecases.maintenance_operations;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// An exception that needs attention: launchpad "needs attention" card, notification bell of the header and
/// the alert cards of the web UI. `entitySet` / `status` name the list report the notification opens.
struct Attention {
    string key;
    string entitySet;
    string status;
    string severity;    /// Error | Warning | Information (Fiori message types)
    string icon;        /// SAP icon
}

/// Exceptions in order of severity.
static immutable Attention[] attentionCatalog = [
    Attention("openBreakdowns", "maintenance-notifications", "", "Error", "sap-icon://alert"),
    Attention("overdueOrders", "maintenance-orders", "", "Error", "sap-icon://lateness"),
    Attention("urgentNotifications", "maintenance-notifications", "outstanding", "Warning", "sap-icon://message-warning"),
    Attention("ordersToRelease", "maintenance-orders", "created", "Warning", "sap-icon://approvals"),
    Attention("ordersToClose", "maintenance-orders", "completed", "Warning", "sap-icon://complete"),
    Attention("plansDue", "maintenance-plans", "active", "Warning", "sap-icon://appointment-2"),
    Attention("warrantyExpiring", "equipment", "", "Warning", "sap-icon://past"),
    Attention("equipmentInMaintenance", "equipment", "inMaintenance", "Information", "sap-icon://machine"),
];

/// Launchpad overview (maintenance monitor): tile KPIs, exceptions that need attention, maintenance figures,
/// the next orders due and the next preventive maintenance due.
class OverviewUseCase {
    private KpiSource[] tiles;
    private MaintenanceSources src;
    private MaintenancePolicy policy;
    private IClock clock;

    this(KpiSource[] tiles, MaintenanceSources src, MaintenancePolicy policy, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.policy = policy;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) @trusted {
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
        immutable year = today[0 .. 4];
        immutable warrantyHorizon = MaintenanceCalendar.addDays(today, policy.warrantyWarningDays);
        auto orders = src.orders.findAll(tenant);
        auto notifications = src.notifications.findAll(tenant);
        auto equipment = src.equipment.findAll(tenant);
        auto plans = src.plans.findAll(tenant);

        auto alerts = Json.emptyObject;
        alerts["openBreakdowns"] = cast(long) notifications.count!(n => n.breakdown && isOpen(n.status));
        alerts["overdueOrders"] = cast(long) orders.count!(o => isOverdue(o, today));
        alerts["urgentNotifications"] = cast(long) notifications.count!(n => n.status == NotificationStatus.outstanding
            && (n.priority == Priority.veryHigh || n.priority == Priority.high));
        alerts["ordersToRelease"] = cast(long) orders.count!(o => o.status == OrderStatus.created);
        alerts["ordersToClose"] = cast(long) orders.count!(o => o.status == OrderStatus.completed);
        alerts["plansDue"] = cast(long) plans.count!(p => MaintenanceCalendar.isDue(p, today));
        alerts["warrantyExpiring"] = cast(long) equipment.count!(e => e.status != EquipmentStatus.decommissioned
            && e.warrantyEndDate.length && e.warrantyEndDate >= today && e.warrantyEndDate <= warrantyHorizon);
        alerts["equipmentInMaintenance"] = cast(long) equipment.count!(e => e.status == EquipmentStatus.inMaintenance);

        // Maintenance figures: backlog, planned share, availability, MTTR, cost of the year.
        auto performance = Json.emptyObject;
        long openOrders, plannedOrders, completedThisMonth;
        double backlogHours = 0;
        double[string] costYtd;
        foreach (ref o; orders) {
            if (MaintenanceOperationsUseCase.isOpen(o.status)) {
                openOrders++;
                backlogHours += o.plannedHours;
            }
            if (o.status != OrderStatus.cancelled && !MaintenanceOperationsUseCase.isRepair(o.orderType))
                plannedOrders++;
            if ((o.status == OrderStatus.completed || o.status == OrderStatus.closed) && o.actualEndDate.length >= 7) {
                if (o.actualEndDate[0 .. 7] == today[0 .. 7]) completedThisMonth++;
                if (o.actualEndDate[0 .. 4] == year) costYtd[o.currency] += o.actualCost;
            }
        }
        immutable relevantOrders = orders.count!(o => o.status != OrderStatus.cancelled);
        double repairHours = 0;
        long repairs;
        foreach (ref n; notifications) {
            if (!n.breakdown) continue;
            immutable h = MaintenanceCalendar.hoursBetween(n.malfunctionStart, n.malfunctionEnd);
            if (!isNaN(h)) {
                repairHours += h;
                repairs++;
            }
        }
        immutable inOperation = equipment.count!(e => e.status != EquipmentStatus.decommissioned
            && e.status != EquipmentStatus.inStorage && e.status != EquipmentStatus.inactive);
        immutable down = equipment.count!(e => e.status == EquipmentStatus.inMaintenance);
        double capacityPerDay = 0;
        foreach (wc; src.workCenters.findAll(tenant))
            if (wc.status == WorkCenterStatus.active) capacityPerDay += wc.capacityHoursPerDay;

        performance["openOrders"] = openOrders;
        performance["backlogHours"] = round(10 * backlogHours) / 10;
        performance["backlogDays"] = capacityPerDay > 0 ? round(10 * backlogHours / capacityPerDay) / 10 : 0.0;
        performance["openNotifications"] = cast(long) notifications.count!(n => isOpen(n.status));
        performance["plannedShare"] = relevantOrders ? round(1000.0 * plannedOrders / relevantOrders) / 10 : 100.0;
        performance["availability"] = inOperation ? round(1000.0 * (inOperation - down) / inOperation) / 10 : 100.0;
        performance["mttrHours"] = repairs ? round(10 * repairHours / repairs) / 10 : 0.0;
        performance["completedThisMonth"] = completedThisMonth;
        performance["costYtd"] = MaintenanceOperationsUseCase.amounts(costYtd);
        performance["equipmentCount"] = cast(long) equipment.length;

        // Next orders due (open work, earliest planned start first).
        auto due = orders.filter!(o => MaintenanceOperationsUseCase.isOpen(o.status)).array;
        due.sort!((a, b) => a.plannedStartDate != b.plannedStartDate ? a.plannedStartDate < b.plannedStartDate
            : a.orderNumber < b.orderNumber);
        auto dueOrders = Json.emptyArray;
        foreach (o; due.length > 6 ? due[0 .. 6] : due) {
            auto j = Json.emptyObject;
            j["id"] = o.id;
            j["orderNumber"] = o.orderNumber;
            j["name"] = o.name;
            j["orderType"] = o.orderType.to!string;
            j["priority"] = o.priority.to!string;
            j["equipmentId"] = o.equipmentId;
            j["workCenterId"] = o.workCenterId;
            j["plannedStartDate"] = o.plannedStartDate;
            j["plannedEndDate"] = o.plannedEndDate;
            j["plannedHours"] = o.plannedHours;
            j["overdue"] = isOverdue(o, today);
            j["status"] = o.status.to!string;
            dueOrders ~= j;
        }

        // Next preventive maintenance (active plans by due date).
        auto upcoming = plans.filter!(p => p.status == PlanStatus.active && p.nextDueDate.length).array;
        upcoming.sort!((a, b) => a.nextDueDate < b.nextDueDate);
        auto upcomingPlans = Json.emptyArray;
        foreach (p; upcoming.length > 6 ? upcoming[0 .. 6] : upcoming) {
            auto j = Json.emptyObject;
            j["id"] = p.id;
            j["planNumber"] = p.planNumber;
            j["name"] = p.name;
            j["cycleLength"] = p.cycleLength;
            j["cycleUnit"] = p.cycleUnit.to!string;
            j["nextDueDate"] = p.nextDueDate;
            j["due"] = MaintenanceCalendar.isDue(p, today);
            j["overdue"] = p.nextDueDate < today;
            upcomingPlans ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = alerts;
        j["performance"] = performance;
        j["orders"] = dueOrders;
        j["plans"] = upcomingPlans;
        j["generatedAt"] = nowIso;
        return j;
    }

    /// Notifications of the header (exceptions with a count, informational ones left out), most severe first.
    Json notifications(const ref Principal actor) {
        auto alerts = overview(actor)["alerts"];
        auto items = Json.emptyArray;
        long total;
        foreach (a; attentionCatalog) {
            immutable n = alerts[a.key].get!long;
            if (n <= 0 || a.severity == "Information") continue;
            auto j = Json.emptyObject;
            j["key"] = a.key;
            j["count"] = n;
            j["severity"] = a.severity;
            j["icon"] = a.icon;
            j["entitySet"] = a.entitySet;
            j["status"] = a.status;
            items ~= j;
            total += n;
        }
        auto j = Json.emptyObject;
        j["total"] = total;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    private static bool isOpen(NotificationStatus s) pure nothrow {
        return s == NotificationStatus.outstanding || s == NotificationStatus.inProcess || s == NotificationStatus.postponed;
    }

    private static bool isOverdue(const ref MaintenanceOrder o, string today) pure {
        immutable end = o.plannedEndDate.length ? o.plannedEndDate : o.plannedStartDate;
        return end.length && end < today && MaintenanceOperationsUseCase.isOpen(o.status);
    }
}
