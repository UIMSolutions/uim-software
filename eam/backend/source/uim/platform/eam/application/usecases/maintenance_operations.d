/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.usecases.maintenance_operations;

import std.algorithm : canFind, filter, max, sort;
import std.array : array;
import std.conv : ConvException, to;
import std.format : format;
import std.math : isNaN, round;
import std.string : strip;
import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.eam.application.dtos;
import uim.platform.eam.application.services;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// Repositories the maintenance processes read from and post to.
struct MaintenanceSources {
    IRepository!FunctionalLocation locations;
    IRepository!Equipment equipment;
    IRepository!WorkCenter workCenters;
    IRepository!MaterialBOM boms;
    IRepository!MaintenanceNotification notifications;
    IRepository!MaintenanceOrder orders;
    IRepository!MaintenancePlan plans;
    IRepository!MaintenanceItem items;
}

/// Process settings (configuration "maintenance").
struct MaintenancePolicy {
    bool equipmentDownDuringRepair = true;      /// corrective / emergency work in progress sets the equipment "inMaintenance"
    bool completeNotificationWithOrder = true;  /// technical completion of the order completes its notification
    bool requireWorkCenterOnRelease = true;     /// orders need a work center to be released
    long warrantyWarningDays = 60;              /// warranty ending within this many days needs attention
}

/// Cross-aggregate rules and system postings of plant maintenance:
///
/// * rules (checked before a change is saved): unique business keys, acyclic location hierarchy, no work on
///   decommissioned objects, active work centers for orders, no completion of notifications with open orders,
///   no decommissioning of equipment with open orders, no items for completed plans;
/// * derivations: document numbers, functional location and work center from the equipment, required dates from
///   the priority, planned end, actual dates from the status, cost estimates from the work center rate,
///   next due dates of plans, item numbers of spare parts;
/// * postings (triggered by domain events after a change): equipment status while it is repaired, notification
///   follow-up of completed, cancelled and deleted orders;
/// * actions: order from a notification, scheduling of preventive maintenance plans, equipment history.
class MaintenanceOperationsUseCase {
    private MaintenanceSources src;
    private MaintenancePolicy policy;
    private IManageEntities!MaintenanceOrder orderUseCase;
    private IClock clock;

    this(MaintenanceSources src, MaintenancePolicy policy, IClock clock) {
        this.src = src;
        this.policy = policy;
        this.clock = clock;
    }

    /// The order interactor used by the actions, so all order rules apply (composition root).
    void useOrders(IManageEntities!MaintenanceOrder orders) {
        this.orderUseCase = orders;
    }

    const(MaintenancePolicy) settings() const {
        return policy;
    }

    // --- Actions and queries -------------------------------------------------------------------------------------

    /// Creates a maintenance order from a notification (POST /api/v1/eam/maintenance-notifications/:id/order).
    /// Object, priority, texts and dates come from the notification; breakdowns become emergency orders.
    /// The notification is put in process and refers to the order.
    MaintenanceOrder createOrderFromNotification(const ref Principal actor, string notificationId, Json overrides) @trusted {
        requireScope(actor, Scope.Edit);
        MaintenanceNotification n;
        if (!src.notifications.tryFind(actor.tenantId, notificationId, n))
            throw new NotFoundException(MaintenanceNotification.entitySet, notificationId);
        if (n.status == NotificationStatus.completed || n.status == NotificationStatus.cancelled)
            throw new ConflictException("error.notificationClosed", [n.notificationNumber, n.status.to!string]);
        MaintenanceOrder existing;
        if (n.orderId.length && src.orders.tryFind(n.tenantId, n.orderId, existing)
                && existing.status != OrderStatus.cancelled)
            throw new ConflictException("error.notificationHasOrder", [n.notificationNumber, existing.orderNumber]);

        if (overrides.type != Json.Type.object) overrides = Json.emptyObject;
        auto payload = Json.emptyObject;
        foreach (key; ["id", "orderNumber", "orderType", "workCenterId", "plannedStartDate", "plannedEndDate",
                "plannedHours", "assignedTo", "notes"])
            if (auto v = key in overrides) payload[key] = *v;
        payload["name"] = n.name;
        payload["description"] = n.description;
        payload["equipmentId"] = n.equipmentId;
        payload["functionalLocationId"] = n.functionalLocationId;
        payload["priority"] = n.priority.to!string;
        payload["notificationId"] = n.id;
        if (!text(payload, "orderType").length)
            payload["orderType"] = (n.breakdown || n.notificationType == NotificationType.breakdown)
                ? OrderType.emergency.to!string : OrderType.corrective.to!string;
        if (!text(payload, "plannedStartDate").length)
            payload["plannedStartDate"] = n.requiredStartDate.length ? n.requiredStartDate : today();
        if (!text(payload, "plannedEndDate").length && n.requiredEndDate.length)
            payload["plannedEndDate"] = n.requiredEndDate;

        auto order = orderUseCase.create(actor, payload);
        n.orderId = order.id;
        if (n.status == NotificationStatus.outstanding || n.status == NotificationStatus.postponed)
            n.status = NotificationStatus.inProcess;
        n.modifiedBy = actor.username;
        n.modifiedAt = clock.nowIso();
        src.notifications.save(n);
        logInfo("notification %s: maintenance order %s created", n.notificationNumber, order.orderNumber);
        return order;
    }

    /// Schedules a preventive maintenance plan (POST /api/v1/eam/maintenance-plans/:id/schedule): creates one
    /// order per active maintenance item for the next due date and advances the plan by one cycle.
    /// Items that already have an order for that date are skipped, so the call is idempotent per cycle.
    MaintenanceOrder[] schedulePlan(const ref Principal actor, string planId) {
        requireScope(actor, Scope.Edit);
        MaintenancePlan plan;
        if (!src.plans.tryFind(actor.tenantId, planId, plan))
            throw new NotFoundException(MaintenancePlan.entitySet, planId);
        if (plan.status != PlanStatus.active)
            throw new ConflictException("error.planNotActive", [plan.planNumber, plan.status.to!string]);
        if (!MaintenanceCalendar.isCalendarUnit(plan.cycleUnit))
            throw new ConflictException("error.planNotCalendar", [plan.planNumber, plan.cycleUnit.to!string]);
        auto items = src.items.findAll(actor.tenantId)
            .filter!(i => i.maintenancePlanId == plan.id && i.status == ItemStatus.active).array;
        if (!items.length)
            throw new ConflictException("error.planWithoutItems", [plan.planNumber]);

        immutable due = plan.nextDueDate.length ? plan.nextDueDate : today();
        auto existing = src.orders.findAll(actor.tenantId)
            .filter!(o => o.maintenancePlanId == plan.id && o.plannedStartDate == due && o.status != OrderStatus.cancelled)
            .array;

        MaintenanceOrder[] created;
        foreach (item; items) {
            if (existing.canFind!(o => o.equipmentId == item.equipmentId
                    && o.functionalLocationId == item.functionalLocationId && o.workCenterId == item.workCenterId))
                continue;
            auto payload = Json.emptyObject;
            payload["name"] = plan.name ~ " · " ~ item.name;
            payload["description"] = item.taskList;
            payload["orderType"] = item.orderType.to!string;
            payload["priority"] = item.priority.to!string;
            payload["equipmentId"] = item.equipmentId;
            payload["functionalLocationId"] = item.functionalLocationId;
            payload["workCenterId"] = item.workCenterId;
            payload["plannedHours"] = item.plannedHours;
            payload["plannedStartDate"] = due;
            payload["maintenancePlanId"] = plan.id;
            created ~= orderUseCase.create(actor, payload);
        }

        plan.lastCallDate = due;
        plan.nextDueDate = MaintenanceCalendar.addCycle(due, plan.cycleLength, plan.cycleUnit);
        plan.callCount++;
        plan.modifiedBy = actor.username;
        plan.modifiedAt = clock.nowIso();
        src.plans.save(plan);
        logInfo("maintenance plan %s scheduled for %s: %s orders, next due %s", plan.planNumber, due, created.length,
            plan.nextDueDate);
        return created;
    }

    /// Scheduling run (POST /api/v1/eam/maintenance-plans/schedule): schedules every plan that is due within its
    /// call horizon once. Returns { plans, orders: [ids] }.
    Json scheduleDuePlans(const ref Principal actor) {
        requireScope(actor, Scope.Edit);
        immutable day = today();
        auto orders = Json.emptyArray;
        long plans;
        foreach (plan; src.plans.findAll(actor.tenantId)) {
            if (!MaintenanceCalendar.isDue(plan, day)) continue;
            try {
                foreach (o; schedulePlan(actor, plan.id)) orders ~= Json(o.id);
                plans++;
            } catch (ConflictException e) {
                logInfo("maintenance plan %s skipped: %s", plan.planNumber, e.messageKey);
            }
        }
        auto j = Json.emptyObject;
        j["plans"] = plans;
        j["orders"] = orders;
        return j;
    }

    /// Maintenance history of an equipment (GET /api/v1/eam/equipment/:id/history): open work, recent orders and
    /// notifications, spare parts, maintenance plans, breakdowns, mean time to repair and maintenance cost.
    Json equipmentHistory(const ref Principal actor, string equipmentId) @trusted {
        requireScope(actor, Scope.Display);
        Equipment e;
        if (!src.equipment.tryFind(actor.tenantId, equipmentId, e))
            throw new NotFoundException(Equipment.entitySet, equipmentId);
        immutable tenant = actor.tenantId;
        immutable year = today()[0 .. 4];

        auto orders = src.orders.findAll(tenant).filter!(o => o.equipmentId == e.id).array;
        orders.sort!((a, b) => a.plannedStartDate > b.plannedStartDate);
        auto notifications = src.notifications.findAll(tenant).filter!(n => n.equipmentId == e.id).array;
        notifications.sort!((a, b) => a.createdAt > b.createdAt);

        long openOrders, openNotifications, breakdowns;
        double repairHours = 0;
        long repairs;
        double[string] costYtd;
        foreach (ref o; orders) {
            if (isOpen(o.status)) openOrders++;
            if ((o.status == OrderStatus.completed || o.status == OrderStatus.closed) && o.actualEndDate.length >= 4
                    && o.actualEndDate[0 .. 4] == year)
                costYtd[o.currency] += o.actualCost;
        }
        foreach (ref n; notifications) {
            if (n.status == NotificationStatus.outstanding || n.status == NotificationStatus.inProcess
                    || n.status == NotificationStatus.postponed)
                openNotifications++;
            if (n.breakdown) {
                breakdowns++;
                immutable h = MaintenanceCalendar.hoursBetween(n.malfunctionStart, n.malfunctionEnd);
                if (!isNaN(h)) {
                    repairHours += h;
                    repairs++;
                }
            }
        }

        auto orderArr = Json.emptyArray;
        foreach (o; orders.length > 10 ? orders[0 .. 10] : orders) {
            auto j = Json.emptyObject;
            j["id"] = o.id;
            j["orderNumber"] = o.orderNumber;
            j["name"] = o.name;
            j["orderType"] = o.orderType.to!string;
            j["priority"] = o.priority.to!string;
            j["plannedStartDate"] = o.plannedStartDate;
            j["actualEndDate"] = o.actualEndDate;
            j["actualCost"] = o.actualCost;
            j["currency"] = o.currency;
            j["status"] = o.status.to!string;
            orderArr ~= j;
        }
        auto notificationArr = Json.emptyArray;
        foreach (n; notifications.length > 10 ? notifications[0 .. 10] : notifications) {
            auto j = Json.emptyObject;
            j["id"] = n.id;
            j["notificationNumber"] = n.notificationNumber;
            j["name"] = n.name;
            j["priority"] = n.priority.to!string;
            j["breakdown"] = n.breakdown;
            j["malfunctionStart"] = n.malfunctionStart;
            j["status"] = n.status.to!string;
            notificationArr ~= j;
        }
        auto parts = Json.emptyArray;
        foreach (b; src.boms.findAll(tenant)) {
            if (b.equipmentId != e.id) continue;
            auto j = Json.emptyObject;
            j["id"] = b.id;
            j["itemNumber"] = b.itemNumber;
            j["materialNumber"] = b.materialNumber;
            j["name"] = b.name;
            j["quantity"] = b.quantity;
            j["unit"] = b.unit;
            j["critical"] = b.critical;
            j["status"] = b.status.to!string;
            parts ~= j;
        }
        parts = sortedBy(parts, "itemNumber");
        auto plans = Json.emptyArray;
        string[] seen;
        foreach (i; src.items.findAll(tenant)) {
            if (i.equipmentId != e.id || seen.canFind(i.maintenancePlanId)) continue;
            MaintenancePlan p;
            if (!src.plans.tryFind(tenant, i.maintenancePlanId, p)) continue;
            seen ~= p.id;
            auto j = Json.emptyObject;
            j["id"] = p.id;
            j["planNumber"] = p.planNumber;
            j["name"] = p.name;
            j["cycle"] = p.cycleLength.to!string ~ " " ~ p.cycleUnit.to!string;
            j["cycleLength"] = p.cycleLength;
            j["cycleUnit"] = p.cycleUnit.to!string;
            j["nextDueDate"] = p.nextDueDate;
            j["status"] = p.status.to!string;
            plans ~= j;
        }

        auto j = Json.emptyObject;
        j["equipmentId"] = e.id;
        j["equipmentNumber"] = e.equipmentNumber;
        j["name"] = e.name;
        j["status"] = e.status.to!string;
        j["criticality"] = e.criticality.to!string;
        j["openOrders"] = openOrders;
        j["openNotifications"] = openNotifications;
        j["breakdowns"] = breakdowns;
        j["mttrHours"] = repairs ? round(10 * repairHours / repairs) / 10 : 0.0;
        j["costYtd"] = amounts(costYtd);
        j["warrantyActive"] = e.warrantyEndDate.length > 0 && e.warrantyEndDate >= today();
        j["orders"] = orderArr;
        j["notifications"] = notificationArr;
        j["spareParts"] = parts;
        j["plans"] = plans;
        return j;
    }

    static bool isOpen(OrderStatus s) pure nothrow {
        return s == OrderStatus.created || s == OrderStatus.released || s == OrderStatus.inProgress;
    }

    /// Order types that take the equipment out of operation while the work is in progress.
    static bool isRepair(OrderType t) pure nothrow {
        return t == OrderType.corrective || t == OrderType.emergency || t == OrderType.overhaul;
    }

    // --- Rules ---------------------------------------------------------------------------------------------------

    /// Business keys are unique per tenant (optionally within a scope, e.g. BOM item numbers per equipment).
    void uniqueRule(T, string field, string scopeField = "")(const ref Principal actor, const ref T before, const ref T after) {
        auto value = __traits(getMember, after, field);
        if (!value.length) return;
        foreach (other; repo!T.findAll(after.tenantId)) {
            if (other.id == after.id || __traits(getMember, other, field) != value) continue;
            static if (scopeField.length)
                if (__traits(getMember, other, scopeField) != __traits(getMember, after, scopeField)) continue;
            throw new ConflictException("error.duplicateKey", [T.entitySet, value]);
        }
    }

    /// The location hierarchy has no cycles; decommissioned locations take no new children.
    void locationRule(const ref Principal actor, const ref FunctionalLocation before, const ref FunctionalLocation after) {
        if (!after.parentLocationId.length || (before.id.length && after.parentLocationId == before.parentLocationId))
            return;
        FunctionalLocation parent;
        if (!src.locations.tryFind(after.tenantId, after.parentLocationId, parent))
            return; // the reference check reports it
        if (parent.status == FunctionalLocationStatus.decommissioned)
            throw new ConflictException("error.locationDecommissioned", [parent.locationLabel]);
        string current = parent.id;
        foreach (depth; 0 .. 64) {
            if (current == after.id)
                throw new ConflictException("error.locationCycle", [after.locationLabel]);
            FunctionalLocation p;
            if (!src.locations.tryFind(after.tenantId, current, p) || !p.parentLocationId.length) return;
            current = p.parentLocationId;
        }
    }

    /// Equipment is installed at a location in operation; it can only be decommissioned without open orders.
    void equipmentRule(const ref Principal actor, const ref Equipment before, const ref Equipment after) {
        if (after.functionalLocationId.length && (before.id.length == 0 || before.functionalLocationId != after.functionalLocationId))
            requireLocationInOperation(after.tenantId, after.functionalLocationId);
        if (after.status == EquipmentStatus.decommissioned && before.status != after.status) {
            foreach (o; src.orders.findAll(after.tenantId))
                if (o.equipmentId == after.id && isOpen(o.status))
                    throw new ConflictException("error.openOrders", [after.equipmentNumber, o.orderNumber]);
        }
    }

    /// New notifications need an object in operation; a notification with an open order cannot be completed.
    void notificationRule(const ref Principal actor, const ref MaintenanceNotification before, const ref MaintenanceNotification after) {
        if (before.id.length == 0 || before.equipmentId != after.equipmentId)
            requireEquipmentInOperation(after.tenantId, after.equipmentId);
        if (before.id.length == 0 || before.functionalLocationId != after.functionalLocationId)
            requireLocationInOperation(after.tenantId, after.functionalLocationId);
        if (after.status == NotificationStatus.completed && before.status != after.status && after.orderId.length) {
            MaintenanceOrder o;
            if (src.orders.tryFind(after.tenantId, after.orderId, o) && isOpen(o.status))
                throw new ConflictException("error.orderOpen", [after.notificationNumber, o.orderNumber]);
        }
    }

    /// Orders need an object and a work center in operation (at creation and release); a released order needs
    /// a work center.
    void orderRule(const ref Principal actor, const ref MaintenanceOrder before, const ref MaintenanceOrder after) {
        immutable isNew = before.id.length == 0;
        immutable entered = isNew || before.status != after.status;
        if (entered && (after.status == OrderStatus.created || after.status == OrderStatus.released)) {
            requireEquipmentInOperation(after.tenantId, after.equipmentId);
            requireLocationInOperation(after.tenantId, after.functionalLocationId);
            WorkCenter wc;
            if (after.workCenterId.length && src.workCenters.tryFind(after.tenantId, after.workCenterId, wc)
                    && wc.status != WorkCenterStatus.active)
                throw new ConflictException("error.workCenterInactive", [wc.workCenterCode]);
        }
        if (entered && after.status == OrderStatus.released && policy.requireWorkCenterOnRelease && !after.workCenterId.length)
            throw new ValidationException([FieldError("workCenterId", "validation.workCenterOnRelease")]);
    }

    /// Items belong to a plan that is not completed.
    void itemRule(const ref Principal actor, const ref MaintenanceItem before, const ref MaintenanceItem after) {
        if (before.id.length && before.maintenancePlanId == after.maintenancePlanId && before.status == after.status)
            return;
        MaintenancePlan p;
        if (src.plans.tryFind(after.tenantId, after.maintenancePlanId, p) && p.status == PlanStatus.completed)
            throw new ConflictException("error.planCompleted", [p.planNumber]);
        requireEquipmentInOperation(after.tenantId, after.equipmentId);
    }

    // --- Derivations ---------------------------------------------------------------------------------------------

    /// Notification number, reporter, location from the equipment, breakdown flag of breakdown notifications,
    /// required dates from the priority, order reference (system).
    void notificationDerivation(const ref Principal actor, const ref MaintenanceNotification before, ref MaintenanceNotification after) {
        after.orderId = before.orderId;
        if (!after.notificationNumber.strip.length) after.notificationNumber = after.id;
        if (!after.reportedBy.strip.length) after.reportedBy = actor.username;
        if (after.notificationType == NotificationType.breakdown) after.breakdown = true;
        locationFromEquipment(after, before);
        if (after.breakdown && !after.malfunctionStart.length && before.id.length == 0)
            after.malfunctionStart = clock.nowIso();
        if (before.id.length == 0 || before.priority != after.priority) {
            immutable window = MaintenanceCalendar.requiredWindowDays(after.priority);
            immutable reported = after.createdAt.length >= 10 ? after.createdAt[0 .. 10] : today();
            if (!after.requiredStartDate.length || (before.id.length && after.requiredStartDate == before.requiredStartDate))
                after.requiredStartDate = MaintenanceCalendar.addDays(reported, window[0]);
            if (!after.requiredEndDate.length || (before.id.length && after.requiredEndDate == before.requiredEndDate))
                after.requiredEndDate = MaintenanceCalendar.addDays(reported, window[1]);
        }
        if (after.status == NotificationStatus.completed && before.status != after.status && after.breakdown
                && !after.malfunctionEnd.length)
            after.malfunctionEnd = clock.nowIso();
    }

    /// Order number, location and work center from the equipment, planned end, actual dates from the status,
    /// cost estimate and actual cost from the work center's hourly rate (as long as they were not overridden).
    void orderDerivation(const ref Principal actor, const ref MaintenanceOrder before, ref MaintenanceOrder after) {
        if (!after.orderNumber.strip.length) after.orderNumber = after.id;
        locationFromEquipment(after, before);
        Equipment e;
        if (!after.workCenterId.length && after.equipmentId.length && src.equipment.tryFind(after.tenantId, after.equipmentId, e))
            after.workCenterId = e.workCenterId;
        if (!after.plannedStartDate.length && before.id.length == 0) after.plannedStartDate = today();
        if (!after.plannedEndDate.length) after.plannedEndDate = after.plannedStartDate;
        immutable entered = before.id.length == 0 || before.status != after.status;
        if (entered && after.status == OrderStatus.inProgress && !after.actualStartDate.length)
            after.actualStartDate = today();
        if (entered && after.status == OrderStatus.completed) {
            if (!after.actualStartDate.length) after.actualStartDate = today();
            if (!after.actualEndDate.length) after.actualEndDate = today();
        }

        WorkCenter wc;
        if (after.workCenterId.length && src.workCenters.tryFind(after.tenantId, after.workCenterId, wc) && wc.hourlyRate > 0) {
            immutable rate = wc.hourlyRate;
            // A value counts as derived while it is 0 or still equals the derivation of the previous hours.
            if (after.estimatedCost == 0 || after.estimatedCost == money(before.plannedHours * rate))
                after.estimatedCost = money(after.plannedHours * rate);
            if (after.actualCost == 0 || after.actualCost == money(before.actualHours * rate))
                after.actualCost = money(after.actualHours * rate);
            if (before.id.length == 0 && wc.currency.length) after.currency = wc.currency;
        }
    }

    /// Location and work center of a maintenance item from its equipment.
    void itemDerivation(const ref Principal actor, const ref MaintenanceItem before, ref MaintenanceItem after) {
        locationFromEquipment(after, before);
        Equipment e;
        if (!after.workCenterId.length && after.equipmentId.length && src.equipment.tryFind(after.tenantId, after.equipmentId, e))
            after.workCenterId = e.workCenterId;
    }

    /// Plan number, start date (today), next due date (the start date, calendar cycles only) and the scheduling
    /// counters (system).
    void planDerivation(const ref Principal actor, const ref MaintenancePlan before, ref MaintenancePlan after) {
        after.lastCallDate = before.lastCallDate;
        after.callCount = before.callCount;
        if (!after.planNumber.strip.length) after.planNumber = after.id;
        if (!after.startDate.length) after.startDate = before.startDate.length ? before.startDate : today();
        // counter-based plans (operating hours, kilometers) are due by meter reading, not by date
        if (!after.nextDueDate.length && MaintenanceCalendar.isCalendarUnit(after.cycleUnit))
            after.nextDueDate = after.startDate;
    }

    /// Item number of a spare part: the next step of ten within the equipment ("0010", "0020", …).
    void bomDerivation(const ref Principal actor, const ref MaterialBOM before, ref MaterialBOM after) {
        if (after.itemNumber.strip.length) return;
        long highest;
        foreach (b; src.boms.findAll(after.tenantId)) {
            if (b.equipmentId != after.equipmentId || b.id == after.id) continue;
            try {
                highest = max(highest, b.itemNumber.strip.to!long);
            } catch (ConvException) {
            }
        }
        after.itemNumber = format("%04d", (highest / 10 + 1) * 10);
    }

    // --- Postings (event handlers) -----------------------------------------------------------------------------

    /// Status change of an order: repairs in progress take the equipment out of operation, the end of the work
    /// puts it back; technical completion completes the notification; cancelled or deleted orders hand their
    /// notification back to planning.
    void orderChanged(MaintenanceOrder o, string previousStatus, bool deleted) {
        immutable current = deleted ? "deleted" : o.status.to!string;
        if (current == previousStatus) return;

        if (policy.equipmentDownDuringRepair && o.equipmentId.length && isRepair(o.orderType)) {
            if (!deleted && o.status == OrderStatus.inProgress)
                setEquipmentStatus(o.tenantId, o.equipmentId, EquipmentStatus.active, EquipmentStatus.inMaintenance);
            else if (previousStatus == OrderStatus.inProgress.to!string && !repairInProgress(o.tenantId, o.equipmentId, o.id))
                setEquipmentStatus(o.tenantId, o.equipmentId, EquipmentStatus.inMaintenance, EquipmentStatus.active);
        }

        MaintenanceNotification n;
        if (!o.notificationId.length || !src.notifications.tryFind(o.tenantId, o.notificationId, n) || n.orderId != o.id)
            return;
        if (deleted || o.status == OrderStatus.cancelled) {
            if (n.status == NotificationStatus.inProcess) {
                n.status = NotificationStatus.outstanding;
                n.orderId = "";
                stamp(n);
                src.notifications.save(n);
                logInfo("notification %s back to outstanding: order %s withdrawn", n.notificationNumber, o.orderNumber);
            }
        } else if (o.status == OrderStatus.completed && policy.completeNotificationWithOrder
                && (n.status == NotificationStatus.inProcess || n.status == NotificationStatus.outstanding)) {
            n.status = NotificationStatus.completed;
            if (n.breakdown && !n.malfunctionEnd.length) n.malfunctionEnd = clock.nowIso();
            stamp(n);
            src.notifications.save(n);
        }
    }

    private bool repairInProgress(TenantId tenant, string equipmentId, string exceptOrder) {
        foreach (o; src.orders.findAll(tenant))
            if (o.id != exceptOrder && o.equipmentId == equipmentId && o.status == OrderStatus.inProgress && isRepair(o.orderType))
                return true;
        return false;
    }

    private void setEquipmentStatus(TenantId tenant, string equipmentId, EquipmentStatus from, EquipmentStatus to) {
        Equipment e;
        if (!src.equipment.tryFind(tenant, equipmentId, e) || e.status != from) return;
        e.status = to;
        stamp(e);
        src.equipment.save(e);
        logInfo("equipment %s: %s → %s", e.equipmentNumber, from, to);
    }

    private void requireEquipmentInOperation(TenantId tenant, string equipmentId) {
        Equipment e;
        if (equipmentId.length && src.equipment.tryFind(tenant, equipmentId, e) && e.status == EquipmentStatus.decommissioned)
            throw new ConflictException("error.equipmentDecommissioned", [e.equipmentNumber]);
    }

    private void requireLocationInOperation(TenantId tenant, string locationId) {
        FunctionalLocation l;
        if (locationId.length && src.locations.tryFind(tenant, locationId, l) && l.status == FunctionalLocationStatus.decommissioned)
            throw new ConflictException("error.locationDecommissioned", [l.locationLabel]);
    }

    /// The functional location of an object follows its equipment, unless one was entered explicitly.
    private void locationFromEquipment(T)(ref T after, const ref T before) {
        if (!after.equipmentId.length) return;
        // empty, or the equipment of an existing object changed while its location was left as it was
        immutable follow = !after.functionalLocationId.length || (before.id.length && before.equipmentId != after.equipmentId
            && after.functionalLocationId == before.functionalLocationId);
        if (!follow) return;
        Equipment e;
        if (src.equipment.tryFind(after.tenantId, after.equipmentId, e) && e.functionalLocationId.length)
            after.functionalLocationId = e.functionalLocationId;
    }

    private string today() {
        return clock.nowIso()[0 .. 10];
    }

    private void stamp(T)(ref T item) {
        item.modifiedBy = "system";
        item.modifiedAt = clock.nowIso();
    }

    private auto repo(T)() {
        static if (is(T == FunctionalLocation)) return src.locations;
        else static if (is(T == Equipment)) return src.equipment;
        else static if (is(T == WorkCenter)) return src.workCenters;
        else static if (is(T == MaterialBOM)) return src.boms;
        else static if (is(T == MaintenanceNotification)) return src.notifications;
        else static if (is(T == MaintenanceOrder)) return src.orders;
        else static if (is(T == MaintenancePlan)) return src.plans;
        else static if (is(T == MaintenanceItem)) return src.items;
        else static assert(0, "no repository for " ~ T.stringof);
    }

    private static double money(double v) pure {
        return round(v * 100) / 100;
    }

    private static string text(Json j, string key) @trusted {
        auto p = key in j;
        return p !is null && p.type == Json.Type.string ? p.get!string.strip : "";
    }

    private static Json sortedBy(Json arr, string key) @trusted {
        Json[] items;
        foreach (v; arr.byValue) items ~= v;
        items.sort!((a, b) => a[key].get!string < b[key].get!string);
        auto r = Json.emptyArray;
        foreach (v; items) r ~= v;
        return r;
    }

    /// [{ currency, value }] sorted by currency.
    static Json amounts(double[string] byCurrency) @trusted {
        auto keys = byCurrency.keys;
        keys.sort();
        auto arr = Json.emptyArray;
        foreach (k; keys) {
            auto j = Json.emptyObject;
            j["currency"] = k;
            j["value"] = byCurrency[k];
            arr ~= j;
        }
        return arr;
    }

    static string fmt(double v) {
        return v == cast(long) v ? (cast(long) v).to!string : format("%.2f", v);
    }
}
