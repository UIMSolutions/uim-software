/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.application.usecases.production_operations;

import std.algorithm : canFind, max, min;
import std.conv : to;
import std.format : format;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import neko.services.mes.application.dtos;
import neko.services.mes.application.services;
import neko.services.mes.domain;
import neko.services.mes.ports;

@safe:

/// Repositories the production processes read from and post to.
struct ProductionSources {
    IRepository!WorkCenter workCenters;
    IRepository!Material materials;
    IRepository!ProductionOrder orders;
    IRepository!Operation operations;
    IRepository!ProductionConfirmation confirmations;
    IRepository!MaterialConsumption consumptions;
    IRepository!Batch batches;
    IRepository!QualityInspection inspections;
    IRepository!Nonconformance nonconformances;
    IRepository!DowntimeEvent downtimes;
}

/// Process settings (configuration "operations").
struct OperationsPolicy {
    double underdeliveryTolerance = 0;      /// percent below the planned quantity an order may still be completed
    double overconfirmationTolerance = 10;  /// percent above the planned quantity an operation may be confirmed
    bool autoCreateOperations = true;       /// default operation 0010 when an order without routing is released
    bool createOutputBatch = true;          /// output batch (quality hold) when an order is completed
    bool autoNonconformance = true;         /// major nonconformance when an inspection is rejected
}

/// Cross-aggregate rules and system postings of the production processes:
///
/// * rules (checked before a change is saved): unique keys, released materials, work center availability,
///   order release before execution, active operations for confirmations, over-confirmation tolerance,
///   released and sufficient batches for consumptions, and the completion gate;
/// * derivations: units of measure, references copied from the operation / batch / order, tolerance check of
///   inspection results, downtime duration, protection of the system roll-up quantities;
/// * postings (triggered by domain events after a change): confirmation roll-up to operation and order,
///   automatic order start, batch quantities, default operation, output batch and nonconformances.
class ProductionOperationsUseCase {
    private ProductionSources src;
    private OperationsPolicy policy;
    private CompletionGate gate;
    private IClock clock;
    private IIdGenerator ids;

    this(ProductionSources src, OperationsPolicy policy, IClock clock, IIdGenerator ids) {
        this.src = src;
        this.policy = policy;
        this.gate.underdeliveryTolerance = policy.underdeliveryTolerance;
        this.clock = clock;
        this.ids = ids;
    }

    const(OperationsPolicy) settings() const {
        return policy;
    }

    // --- Queries -------------------------------------------------------------------------------

    /// Completion readiness of an order (GET /api/v1/mes/production-orders/:id/readiness).
    CompletionReadiness readiness(const ref Principal actor, string orderId) {
        requireScope(actor, Scope.Display);
        ProductionOrder o;
        if (!src.orders.tryFind(actor.tenantId, orderId, o))
            throw new NotFoundException(ProductionOrder.entitySet, orderId);
        return evaluate(o);
    }

    CompletionReadiness evaluate(const ref ProductionOrder o) {
        Operation[] ops;
        foreach (x; src.operations.findAll(o.tenantId))
            if (x.productionOrderId == o.id) ops ~= x;
        QualityInspection[] qis;
        foreach (x; src.inspections.findAll(o.tenantId))
            if (x.productionOrderId == o.id) qis ~= x;
        Nonconformance[] ncs;
        foreach (x; src.nonconformances.findAll(o.tenantId))
            if (x.productionOrderId == o.id) ncs ~= x;
        Material m;
        immutable allowance = src.materials.tryFind(o.tenantId, o.materialId, m) ? m.scrapAllowancePercent : 0.0;
        return gate.evaluate(o, ops, qis, ncs, allowance);
    }

    /// Batch genealogy (GET /api/v1/mes/batches/:id/genealogy): where-from and where-used.
    Json genealogy(const ref Principal actor, string batchId) {
        requireScope(actor, Scope.Display);
        Batch b;
        if (!src.batches.tryFind(actor.tenantId, batchId, b))
            throw new NotFoundException(Batch.entitySet, batchId);
        auto g = Genealogy(src.batches.findAll(actor.tenantId), src.consumptions.findAll(actor.tenantId));
        auto j = Json.emptyObject;
        j["batch"] = toJson(b);
        j["whereFrom"] = nodesView(g.whereFrom(batchId));
        j["whereUsed"] = nodesView(g.whereUsed(batchId));
        return j;
    }

    /// OEE of the work centers for a day (yyyy-mm-dd): planned time from the shift model, downtime overlapping
    /// the day (open events up to now), yield and scrap of the confirmations posted that day.
    Json performance(TenantId tenant, string day) {
        immutable dayStart = isoToUnix(day ~ "T00:00:00Z");
        immutable dayEnd = dayStart + 86_400;
        immutable now = clock.nowUnix();
        auto downtimes = src.downtimes.findAll(tenant);
        auto confirmations = src.confirmations.findAll(tenant);

        auto centers = Json.emptyArray;
        double planned = 0, down = 0, ideal = 0, total = 0, good = 0;
        foreach (w; src.workCenters.findAll(tenant)) {
            if (w.status == WorkCenterStatus.retired) continue;
            immutable wPlanned = w.hoursPerShift * w.shiftsPerDay * 60;
            double wDown = 0, wTotal = 0, wGood = 0;
            foreach (ref d; downtimes) {
                if (d.workCenterId != w.id) continue;
                immutable s = isoToUnix(d.startedAt);
                if (s == long.min) continue;
                auto e = d.endedAt.length ? isoToUnix(d.endedAt) : now;
                if (e == long.min) e = now;
                immutable overlap = min(e, dayEnd) - max(s, dayStart);
                if (overlap > 0) wDown += overlap / 60.0;
            }
            foreach (ref c; confirmations) {
                if (c.workCenterId != w.id || c.status != ConfirmationStatus.posted) continue;
                if (c.postedAt.length < 10 || c.postedAt[0 .. 10] != day) continue;
                wTotal += c.yieldQuantity + c.scrapQuantity;
                wGood += c.yieldQuantity;
            }
            auto e = ProductionLedger.oee(wPlanned, wDown, w.idealRatePerHour, wTotal, wGood);
            auto j = oeeView(e);
            j["workCenterId"] = w.id;
            j["workCenterCode"] = w.workCenterCode;
            j["name"] = w.name;
            j["status"] = w.status.to!string;
            j["yield"] = wGood;
            j["scrap"] = wTotal - wGood;
            centers ~= j;
            planned += wPlanned;
            down += e.downtimeMinutes;
            total += wTotal;
            good += wGood;
            ideal += w.idealRatePerHour > 0 ? w.idealRatePerHour * (wPlanned - e.downtimeMinutes) / 60 : wTotal;
        }
        // Overall OEE from the sums (ideal output as rate 60/h over its "minutes").
        auto overall = ProductionLedger.oee(planned, down, ideal > 0 && planned > down ? ideal * 60 / (planned - down) : 0,
            total, good);
        auto j = oeeView(overall);
        j["day"] = day;
        j["yield"] = good;
        j["scrap"] = total - good;
        j["workCenters"] = centers;
        return j;
    }

    // --- Rules -------------------------------------------------------------------------------------

    /// Business keys are unique: work center code, material number, order number per tenant; batch number per
    /// material; operation number per order.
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

    /// Release needs a usable material; completion needs a passed completion gate.
    void orderRule(const ref Principal actor, const ref ProductionOrder before, const ref ProductionOrder after) {
        immutable entered = before.id.length == 0 || before.status != after.status;
        if (entered && after.status == OrderStatus.released) {
            Material m;
            if (src.materials.tryFind(after.tenantId, after.materialId, m) && m.status != MaterialStatus.active)
                throw new ConflictException("error.materialBlocked", [m.materialNumber, m.status.to!string]);
        }
        if (entered && after.status == OrderStatus.completed) {
            auto r = evaluate(after);
            if (r.ready) return;
            FieldError[] details;
            foreach (b; r.blockers)
                details ~= FieldError("status", b, r.messageArgs);
            throw new MesException(ErrorKind.conflict, "error.completionGate", [after.orderNumber], details);
        }
    }

    /// Operations belong to an open order; starting needs a released order and an available work center.
    void operationRule(const ref Principal actor, const ref Operation before, const ref Operation after) {
        ProductionOrder o;
        if (!src.orders.tryFind(after.tenantId, after.productionOrderId, o))
            return; // reference check reports it
        if (before.id.length == 0 && isOrderLocked(o))
            throw new ConflictException("error.orderLocked", [o.orderNumber, o.status.to!string]);
        if (after.status != OperationStatus.active || (before.id.length && before.status == OperationStatus.active))
            return;
        requireOrderReleased(o);
        requireWorkCenterAvailable(after.tenantId, after.workCenterId);
    }

    /// Confirmations are posted to active operations of released orders within the over-confirmation tolerance.
    void confirmationRule(const ref Principal actor, const ref ProductionConfirmation before,
        const ref ProductionConfirmation after) {
        Operation op;
        if (!src.operations.tryFind(after.tenantId, after.operationId, op))
            return;
        ProductionOrder o;
        immutable hasOrder = src.orders.tryFind(after.tenantId, op.productionOrderId, o);
        if (before.id.length) {
            // Reversal: not after the order was closed.
            if (hasOrder && after.status == ConfirmationStatus.reversed && before.status != after.status
                    && (o.status == OrderStatus.closed || o.status == OrderStatus.cancelled))
                throw new ConflictException("error.orderLocked", [o.orderNumber, o.status.to!string]);
            return;
        }
        if (op.status != OperationStatus.active)
            throw new ConflictException("error.operationNotActive", [op.operationNumber, op.status.to!string]);
        if (hasOrder) requireOrderReleased(o);
        requireWorkCenterAvailable(after.tenantId, op.workCenterId);
        immutable planned = op.plannedQuantity > 0 ? op.plannedQuantity : (hasOrder ? o.plannedQuantity : 0);
        if (ProductionLedger.exceedsPlan(planned, op.confirmedQuantity, after.yieldQuantity, policy.overconfirmationTolerance))
            throw new ValidationException([FieldError("yieldQuantity", "validation.overconfirmation",
                [fmt(policy.overconfirmationTolerance), fmt(planned), fmt(op.confirmedQuantity)])]);
    }

    /// Consumptions need a released order and a released, unexpired batch with enough quantity left.
    void consumptionRule(const ref Principal actor, const ref MaterialConsumption before,
        const ref MaterialConsumption after) {
        if (before.id.length) return;
        ProductionOrder o;
        if (src.orders.tryFind(after.tenantId, after.productionOrderId, o))
            requireOrderReleased(o);
        Batch b;
        if (!src.batches.tryFind(after.tenantId, after.batchId, b))
            return;
        if (b.status != BatchStatus.released)
            throw new ConflictException("error.batchNotReleased", [b.batchNumber, b.status.to!string]);
        if (b.expiryDate.length && b.expiryDate < clock.nowIso()[0 .. 10])
            throw new ConflictException("error.batchExpired", [b.batchNumber, b.expiryDate]);
        if (after.quantity > b.quantity + 1e-9)
            throw new ConflictException("error.insufficientBatchQuantity", [b.batchNumber, fmt(b.quantity), b.unit]);
        if (b.productionOrderId.length && b.productionOrderId == after.productionOrderId)
            throw new ConflictException("error.consumeOwnOutput", [b.batchNumber]);
    }

    // --- Derivations ---------------------------------------------------------------------------

    /// Unit of measure from the material master when none was entered or the material changed.
    void unitDerivation(T)(const ref Principal actor, const ref T before, ref T after) {
        if (!after.materialId.length || (before.id.length && before.materialId == after.materialId && after.unit.length))
            return;
        Material m;
        if (src.materials.tryFind(after.tenantId, after.materialId, m) && m.baseUnit.length
                && (!after.unit.length || after.unit == "EA"))
            after.unit = m.baseUnit;
    }

    /// Confirmed and scrap quantities of orders are the roll-up of the confirmations (system).
    void orderDerivation(const ref Principal actor, const ref ProductionOrder before, ref ProductionOrder after) {
        after.confirmedQuantity = before.confirmedQuantity;
        after.scrapQuantity = before.scrapQuantity;
    }

    /// New operations default to the order's quantity, unit and lead work center; quantities are system values.
    void operationDerivation(const ref Principal actor, const ref Operation before, ref Operation after) {
        after.confirmedQuantity = before.confirmedQuantity;
        after.scrapQuantity = before.scrapQuantity;
        if (before.id.length) {
            after.productionOrderId = before.productionOrderId;   // operations do not move between orders
            return;
        }
        ProductionOrder o;
        if (!src.orders.tryFind(after.tenantId, after.productionOrderId, o))
            return;
        if (after.plannedQuantity <= 0) after.plannedQuantity = o.plannedQuantity;
        if (!after.unit.length || after.unit == "EA") after.unit = o.unit;
        if (!after.workCenterId.length) after.workCenterId = o.workCenterId;
    }

    /// Order, work center and unit of a confirmation come from its operation; posted values are immutable.
    void confirmationDerivation(const ref Principal actor, const ref ProductionConfirmation before,
        ref ProductionConfirmation after) {
        if (before.id.length) {
            after.operationId = before.operationId;
            after.productionOrderId = before.productionOrderId;
            after.workCenterId = before.workCenterId;
            return;
        }
        Operation op;
        if (!src.operations.tryFind(after.tenantId, after.operationId, op))
            return;
        after.productionOrderId = op.productionOrderId;
        after.workCenterId = op.workCenterId;
        if (!after.unit.length || after.unit == "EA") after.unit = op.unit;
    }

    /// Material and unit of a consumption come from the batch.
    void consumptionDerivation(const ref Principal actor, const ref MaterialConsumption before,
        ref MaterialConsumption after) {
        if (before.id.length) {
            after.batchId = before.batchId;
            after.materialId = before.materialId;
            after.productionOrderId = before.productionOrderId;
            return;
        }
        Batch b;
        if (!src.batches.tryFind(after.tenantId, after.batchId, b))
            return;
        after.materialId = b.materialId;
        if (!after.unit.length || after.unit == "EA") after.unit = b.unit;
    }

    /// Material of an inspection (from the batch, else the order) and the tolerance check of the result:
    /// variable characteristics (limits set) are within tolerance if lower ≤ measured ≤ upper and no defects
    /// were found; attributive characteristics if no defects were found.
    void inspectionDerivation(const ref Principal actor, const ref QualityInspection before, ref QualityInspection after) {
        Batch b;
        ProductionOrder o;
        if (after.batchId.length && src.batches.tryFind(after.tenantId, after.batchId, b))
            after.materialId = b.materialId;
        else if (after.productionOrderId.length && src.orders.tryFind(after.tenantId, after.productionOrderId, o))
            after.materialId = o.materialId;
        immutable variable = after.lowerLimit != 0 || after.upperLimit != 0;
        after.withinTolerance = after.defectCount == 0
            && (!variable || (after.measuredValue >= after.lowerLimit && after.measuredValue <= after.upperLimit));
    }

    /// Material of a nonconformance from the batch or order, work center from the operation.
    void nonconformanceDerivation(const ref Principal actor, const ref Nonconformance before, ref Nonconformance after) {
        Batch b;
        ProductionOrder o;
        Operation op;
        if (after.batchId.length && src.batches.tryFind(after.tenantId, after.batchId, b))
            after.materialId = b.materialId;
        else if (after.productionOrderId.length && src.orders.tryFind(after.tenantId, after.productionOrderId, o))
            after.materialId = o.materialId;
        if (!after.workCenterId.length && after.operationId.length
                && src.operations.tryFind(after.tenantId, after.operationId, op))
            after.workCenterId = op.workCenterId;
        if (!after.unit.length || after.unit == "EA") {
            Material m;
            if (after.materialId.length && src.materials.tryFind(after.tenantId, after.materialId, m) && m.baseUnit.length)
                after.unit = m.baseUnit;
        }
    }

    /// Downtime: start defaults to now, closing sets the end to now if missing, duration in minutes (system).
    void downtimeDerivation(const ref Principal actor, const ref DowntimeEvent before, ref DowntimeEvent after) {
        immutable now = clock.nowIso();
        if (!after.startedAt.length) after.startedAt = now;
        if (after.status == DowntimeStatus.closed && !after.endedAt.length) after.endedAt = now;
        after.durationMinutes = 0;
        if (after.endedAt.length) {
            immutable s = isoToUnix(after.startedAt), e = isoToUnix(after.endedAt);
            if (s != long.min && e != long.min && e >= s)
                after.durationMinutes = (e - s) / 60.0;
        }
    }

    // --- Postings (event handlers) -----------------------------------------------------------------

    /// Posted or reversed confirmation: re-computes the operation (and order) quantities from all posted
    /// confirmations; a final confirmation completes the operation; the first activity starts the order.
    void postConfirmation(ProductionConfirmation c) {
        Operation op;
        if (!src.operations.tryFind(c.tenantId, c.operationId, op))
            return;
        auto q = ProductionLedger.operationTotals(src.confirmations.findAll(c.tenantId), op.id);
        op.confirmedQuantity = q.yield_;
        op.scrapQuantity = q.scrap;
        if (c.status == ConfirmationStatus.posted && c.finalConfirmation && op.status == OperationStatus.active) {
            op.status = OperationStatus.completed;
            op.completedBy = c.postedBy.length ? c.postedBy : "system";
            op.completedAt = clock.nowIso();
        }
        stamp(op);
        src.operations.save(op);
        rollUpOrder(c.tenantId, op.productionOrderId, true);
    }

    /// Operation started: the order is in process.
    void operationStarted(Operation op) {
        rollUpOrder(op.tenantId, op.productionOrderId, true);
    }

    /// Operation changed (completed, cancelled, deleted): order quantities follow.
    void operationChanged(Operation op) {
        rollUpOrder(op.tenantId, op.productionOrderId, false);
    }

    /// Posted consumption reduces the batch (consumed when empty), a reversal returns the quantity.
    void postConsumption(MaterialConsumption k, bool reversal) {
        Batch b;
        if (!src.batches.tryFind(k.tenantId, k.batchId, b))
            return;
        if (reversal) {
            b.quantity += k.quantity;
            if (b.status == BatchStatus.consumed && b.quantity > 0) b.status = BatchStatus.released;
        } else {
            b.quantity = max(0.0, b.quantity - k.quantity);
            if (b.quantity <= 1e-9) {
                b.quantity = 0;
                b.status = BatchStatus.consumed;
            }
        }
        stamp(b);
        src.batches.save(b);
        if (!reversal) rollUpOrder(k.tenantId, k.productionOrderId, true);
    }

    /// Released order without routing: default operation 0010 at the lead work center.
    Operation[] createDefaultOperation(ProductionOrder o) {
        if (!policy.autoCreateOperations) return null;
        foreach (x; src.operations.findAll(o.tenantId))
            if (x.productionOrderId == o.id) return null;
        if (!o.workCenterId.length) {
            logWarn("order %s released without operations and without a lead work center", o.orderNumber);
            return null;
        }
        Material m;
        Operation op;
        op.id = ids.next(Operation.entitySet);
        op.tenantId = o.tenantId;
        op.productionOrderId = o.id;
        op.operationNumber = "0010";
        op.name = src.materials.tryFind(o.tenantId, o.materialId, m) ? "Produce " ~ m.name : "Production";
        op.workCenterId = o.workCenterId;
        op.plannedQuantity = o.plannedQuantity;
        op.unit = o.unit;
        create(op);
        logInfo("operation %s 0010 created for order %s", op.id, o.orderNumber);
        return [op];
    }

    /// Completed order: output batch of the confirmed yield, in quality hold until released.
    Batch[] createOutputBatch(ProductionOrder o) {
        if (!policy.createOutputBatch || o.outputBatchId.length || o.confirmedQuantity <= 0) return null;
        Material m;
        immutable hasMaterial = src.materials.tryFind(o.tenantId, o.materialId, m);
        if (hasMaterial && !m.batchManaged) return null;
        Batch b;
        b.id = ids.next(Batch.entitySet);
        b.tenantId = o.tenantId;
        b.batchNumber = o.orderNumber;
        b.materialId = o.materialId;
        b.productionOrderId = o.id;
        b.quantity = o.confirmedQuantity;
        b.unit = o.unit;
        immutable now = clock.nowUnix();
        b.manufactureDate = clock.iso(now)[0 .. 10];
        if (hasMaterial && m.shelfLifeDays > 0)
            b.expiryDate = clock.iso(now + m.shelfLifeDays * 86_400)[0 .. 10];
        b.status = BatchStatus.qualityHold;
        create(b);
        if (src.orders.tryFind(o.tenantId, o.id, o)) {
            o.outputBatchId = b.id;
            stamp(o);
            src.orders.save(o);
        }
        logInfo("output batch %s (%s %s) created for order %s", b.batchNumber, b.quantity, b.unit, o.orderNumber);
        return [b];
    }

    /// Rejected inspection: a major nonconformance (once per inspection) and a blocked batch.
    Nonconformance[] postRejection(QualityInspection q) {
        Batch b;
        if (q.batchId.length && src.batches.tryFind(q.tenantId, q.batchId, b)
                && (b.status == BatchStatus.qualityHold || b.status == BatchStatus.released)) {
            b.status = BatchStatus.blocked;
            b.blockReason = "Inspection " ~ q.id ~ " rejected: " ~ q.characteristic;
            stamp(b);
            src.batches.save(b);
        }
        if (!policy.autoNonconformance) return null;
        foreach (x; src.nonconformances.findAll(q.tenantId))
            if (x.inspectionId == q.id) return null;
        Nonconformance n;
        n.id = ids.next(Nonconformance.entitySet);
        n.tenantId = q.tenantId;
        n.title = "Rejected: " ~ q.characteristic;
        n.productionOrderId = q.productionOrderId;
        n.operationId = q.operationId;
        n.batchId = q.batchId;
        n.materialId = q.materialId;
        n.inspectionId = q.id;
        n.severity = Severity.major;
        n.quantity = q.sampleSize;
        n.description = q.deviationReason.length ? q.deviationReason
            : format("Measured %s %s (limits %s .. %s), %s defects", q.measuredValue, q.unitOfMeasure, q.lowerLimit,
                q.upperLimit, q.defectCount);
        Operation op;
        if (q.operationId.length && src.operations.tryFind(q.tenantId, q.operationId, op))
            n.workCenterId = op.workCenterId;
        create(n);
        return [n];
    }

    /// Order quantities from its operations; `start` moves a released order to in process (actual start).
    private void rollUpOrder(TenantId tenant, string orderId, bool start) {
        ProductionOrder o;
        if (!orderId.length || !src.orders.tryFind(tenant, orderId, o))
            return;
        Operation[] ops;
        foreach (x; src.operations.findAll(tenant))
            if (x.productionOrderId == orderId) ops ~= x;
        auto q = ProductionLedger.orderTotals(ops);
        immutable changed = o.confirmedQuantity != q.yield_ || o.scrapQuantity != q.scrap
            || (start && o.status == OrderStatus.released);
        if (!changed) return;
        o.confirmedQuantity = q.yield_;
        o.scrapQuantity = q.scrap;
        if (start && o.status == OrderStatus.released) {
            o.status = OrderStatus.inProcess;
            if (!o.actualStart.length) o.actualStart = clock.nowIso();
        }
        stamp(o);
        src.orders.save(o);
    }

    private void requireOrderReleased(const ref ProductionOrder o) {
        if (o.status != OrderStatus.released && o.status != OrderStatus.inProcess)
            throw new ConflictException("error.orderNotReleased", [o.orderNumber, o.status.to!string]);
    }

    private void requireWorkCenterAvailable(TenantId tenant, string workCenterId) {
        WorkCenter w;
        if (workCenterId.length && src.workCenters.tryFind(tenant, workCenterId, w) && w.status != WorkCenterStatus.active)
            throw new ConflictException("error.workCenterUnavailable", [w.workCenterCode, w.status.to!string]);
    }

    private static bool isOrderLocked(const ref ProductionOrder o) pure nothrow {
        return [OrderStatus.completed, OrderStatus.closed, OrderStatus.cancelled].canFind(o.status);
    }

    private void create(T)(ref T item) {
        item.createdBy = "system";
        item.createdAt = clock.nowIso();
        item.modifiedBy = item.createdBy;
        item.modifiedAt = item.createdAt;
        repo!T.save(item);
    }

    private void stamp(T)(ref T item) {
        item.modifiedBy = "system";
        item.modifiedAt = clock.nowIso();
    }

    private auto repo(T)() {
        static if (is(T == WorkCenter)) return src.workCenters;
        else static if (is(T == Material)) return src.materials;
        else static if (is(T == ProductionOrder)) return src.orders;
        else static if (is(T == Operation)) return src.operations;
        else static if (is(T == Batch)) return src.batches;
        else static if (is(T == Nonconformance)) return src.nonconformances;
        else static assert(0, "no repository for " ~ T.stringof);
    }

    private static string fmt(double v) {
        return v == cast(long) v ? (cast(long) v).to!string : format("%.2f", v);
    }
}

/// JSON view of a completion readiness evaluation.
Json readinessView(const CompletionReadiness r, double underdeliveryTolerance) {
    auto j = Json.emptyObject;
    j["operations"] = r.operations;
    j["openOperations"] = r.openOperations;
    j["planned"] = r.planned;
    j["confirmed"] = r.confirmed;
    j["confirmedPercent"] = r.confirmedPercent;
    j["scrap"] = r.scrap;
    j["scrapPercent"] = r.scrapPercent;
    j["scrapAllowance"] = r.scrapAllowance;
    j["inspections"] = r.inspections;
    j["openInspections"] = r.openInspections;
    j["rejectedInspections"] = r.rejectedInspections;
    j["openNonconformances"] = r.openNonconformances;
    j["minorNonconformances"] = r.minorNonconformances;
    j["finalInspection"] = r.finalInspection;
    j["underdeliveryTolerance"] = underdeliveryTolerance;
    j["ready"] = r.ready;
    auto blockers = Json.emptyArray;
    foreach (b; r.blockers) blockers ~= Json(b);
    j["blockers"] = blockers;
    auto warnings = Json.emptyArray;
    foreach (w; r.warnings) warnings ~= Json(w);
    j["warnings"] = warnings;
    auto args = Json.emptyArray;
    foreach (a; r.messageArgs) args ~= Json(a);
    j["messageArgs"] = args;
    return j;
}

/// JSON view of an OEE evaluation (ratios as percent).
Json oeeView(const Oee e) {
    auto j = Json.emptyObject;
    j["plannedMinutes"] = e.plannedMinutes;
    j["downtimeMinutes"] = e.downtimeMinutes;
    j["availability"] = 100 * e.availability;
    j["performance"] = 100 * e.performance;
    j["quality"] = 100 * e.quality;
    j["oee"] = 100 * e.oee;
    return j;
}

private Json nodesView(const GenealogyNode[] nodes) {
    auto arr = Json.emptyArray;
    foreach (n; nodes) {
        auto j = Json.emptyObject;
        j["batchId"] = n.batchId;
        j["batchNumber"] = n.batchNumber;
        j["materialId"] = n.materialId;
        j["productionOrderId"] = n.productionOrderId;
        j["quantity"] = n.quantity;
        j["level"] = n.level;
        arr ~= j;
    }
    return arr;
}
