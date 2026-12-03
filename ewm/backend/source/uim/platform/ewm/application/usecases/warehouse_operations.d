/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.usecases.warehouse_operations;

import std.algorithm : canFind, filter, min, sort;
import std.array : array;
import std.conv : to;
import std.format : format;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.ewm.application.services;
import uim.platform.ewm.domain;
import uim.platform.ewm.ports;

@safe:

/// Repositories the warehouse processes read from and post to.
struct WarehouseSources {
    IRepository!Warehouse warehouses;
    IRepository!StorageBin bins;
    IRepository!Product products;
    IRepository!StockItem stock;
    IRepository!HandlingUnit handlingUnits;
    IRepository!InboundDelivery inbound;
    IRepository!OutboundDelivery outbound;
    IRepository!WarehouseTask tasks;
    IRepository!Resource resources;
    IRepository!PhysicalInventory counts;
}

/// Process settings (configuration "operations").
struct OperationsPolicy {
    double overdeliveryTolerance = 10;   /// percent above the expected quantity a goods receipt may exceed
    bool allowPartialGoodsIssue;         /// goods issue of partly picked deliveries
    bool autoCreateTasks = true;         /// putaway tasks on goods receipt, picking tasks on picking start
}

/// Cross-aggregate rules and system postings of the warehouse processes:
///
/// * rules (checked before a change is saved): frozen warehouses, unique keys, bins of the same warehouse,
///   bin blocking and capacity, stock availability, resource availability, over-delivery tolerance and the
///   goods issue gate;
/// * derivations: units of measure from the product master, book quantity of physical inventory documents;
/// * postings (triggered by domain events after a change): goods receipt to the door bin and putaway tasks,
///   FIFO picking tasks, stock movements of confirmed tasks, delivery progress, goods issue and inventory
///   differences.
class WarehouseOperationsUseCase {
    private WarehouseSources src;
    private OperationsPolicy policy;
    private GoodsIssueGate gate;
    private IClock clock;
    private IIdGenerator ids;

    this(WarehouseSources src, OperationsPolicy policy, IClock clock, IIdGenerator ids) {
        this.src = src;
        this.policy = policy;
        this.gate.allowPartial = policy.allowPartialGoodsIssue;
        this.clock = clock;
        this.ids = ids;
    }

    const(OperationsPolicy) settings() const {
        return policy;
    }

    // --- Goods issue gate ------------------------------------------------------------------------

    /// Readiness of a delivery (GET /api/v1/ewm/outbound-deliveries/:id/readiness).
    GoodsIssueReadiness readiness(const ref Principal actor, string deliveryId) {
        requireScope(actor, Scope.Display);
        OutboundDelivery d;
        if (!src.outbound.tryFind(actor.tenantId, deliveryId, d))
            throw new NotFoundException(OutboundDelivery.entitySet, deliveryId);
        return evaluate(d);
    }

    GoodsIssueReadiness evaluate(const ref OutboundDelivery d) {
        WarehouseTask[] tasks;
        foreach (t; src.tasks.findAll(d.tenantId))
            if (t.outboundDeliveryId == d.id) tasks ~= t;
        HandlingUnit[] hus;
        foreach (hu; src.handlingUnits.findAll(d.tenantId))
            if (hu.outboundDeliveryId == d.id) hus ~= hu;
        return gate.evaluate(d, tasks, hus);
    }

    // --- Rules -------------------------------------------------------------------------------------

    /// Objects of a blocked or closed warehouse are frozen.
    void warehouseRule(T)(const ref Principal actor, const ref T before, const ref T after) {
        Warehouse w;
        if (!src.warehouses.tryFind(after.tenantId, after.warehouseId, w))
            return; // reference check reports it
        if (w.status == WarehouseStatus.blocked || w.status == WarehouseStatus.closed)
            throw new ConflictException("error.warehouseLocked", [w.warehouseNumber, w.status.to!string]);
    }

    /// Business keys are unique: warehouse number per tenant, bin code per warehouse, product number per tenant.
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

    /// Bins referenced by an object must belong to the object's warehouse.
    void binWarehouseRule(T, fields...)(const ref Principal actor, const ref T before, const ref T after) {
        FieldError[] errors;
        static foreach (field; fields) {{
            auto binId = __traits(getMember, after, field);
            StorageBin bin;
            if (binId.length && src.bins.tryFind(after.tenantId, binId, bin) && bin.warehouseId != after.warehouseId)
                errors ~= FieldError(field, "validation.binWarehouse", [bin.binCode]);
        }}
        if (errors.length) throw new ValidationException(errors);
    }

    /// Quants of batch-managed products need a batch.
    void stockRule(const ref Principal actor, const ref StockItem before, const ref StockItem after) {
        Product p;
        if (!after.batch.length && src.products.tryFind(after.tenantId, after.productId, p) && p.batchManaged)
            throw new ValidationException([FieldError("batch", "validation.batchRequired", [p.productNumber])]);
    }

    /// Warehouse tasks: confirmed and cancelled tasks are immutable; bins must allow putaway / removal;
    /// resources must be available; confirmation needs available stock in the source and room in the destination.
    void taskRule(const ref Principal actor, const ref WarehouseTask before, const ref WarehouseTask after) {
        immutable isNew = before.id.length == 0;
        if (!isNew && (before.status == TaskStatus.confirmed || before.status == TaskStatus.cancelled)) {
            ensureUnchanged(before, after);
            return;
        }
        if (after.status == TaskStatus.cancelled)
            return;

        StorageBin source, destination;
        immutable hasSource = after.sourceBinId.length && src.bins.tryFind(after.tenantId, after.sourceBinId, source);
        immutable hasDestination = after.destinationBinId.length
            && src.bins.tryFind(after.tenantId, after.destinationBinId, destination);
        if (hasSource && !StockLedger.removalAllowed(source))
            throw new ConflictException("error.binBlocked", [source.binCode, source.status.to!string]);
        if (hasDestination && !StockLedger.putawayAllowed(destination))
            throw new ConflictException("error.binBlocked", [destination.binCode, destination.status.to!string]);

        if (after.resourceId.length && (isNew || after.resourceId != before.resourceId || after.status != before.status)) {
            Resource r;
            if (src.resources.tryFind(after.tenantId, after.resourceId, r)
                    && (r.status == ResourceStatus.offline || r.status == ResourceStatus.maintenance))
                throw new ConflictException("error.resourceUnavailable", [r.name, r.status.to!string]);
        }

        if (after.status != TaskStatus.confirmed || (!isNew && before.status == TaskStatus.confirmed))
            return;
        immutable qty = after.confirmedQuantity > 0 ? after.confirmedQuantity : after.quantity;
        auto stock = src.stock.findAll(after.tenantId);
        if (hasSource) {
            auto avail = StockLedger.available(stock, source.id, after.productId, after.batch);
            if (avail < qty)
                throw new ConflictException("error.insufficientStock", [after.productId, source.binCode, fmt(avail)]);
        }
        if (hasDestination) {
            auto current = StockLedger.binQuantity(stock, destination.id);
            if (!StockLedger.fits(destination, current, qty))
                throw new ConflictException("error.binCapacity", [destination.binCode, fmt(destination.maxQuantity)]);
        }
    }

    /// Goods receipt within the over-delivery tolerance.
    void inboundRule(const ref Principal actor, const ref InboundDelivery before, const ref InboundDelivery after) {
        if (after.expectedQuantity > 0
                && after.receivedQuantity > after.expectedQuantity * (1 + policy.overdeliveryTolerance / 100))
            throw new ValidationException([FieldError("receivedQuantity", "validation.overdelivery",
                [fmt(policy.overdeliveryTolerance), fmt(after.expectedQuantity)])]);
    }

    /// Goods issue requires a passed goods issue gate.
    void outboundRule(const ref Principal actor, const ref OutboundDelivery before, const ref OutboundDelivery after) {
        if (after.status != OutboundStatus.goodsIssued || (before.id.length && before.status == OutboundStatus.goodsIssued))
            return;
        auto r = evaluate(after);
        if (r.ready)
            return;
        FieldError[] details;
        foreach (b; r.blockers)
            details ~= FieldError("status", b, [r.openTasks.to!string, fmt(r.picked), fmt(r.requested),
                r.unpackedHandlingUnits.to!string]);
        throw new EwmException(ErrorKind.conflict, "error.goodsIssueGate", [after.deliveryNumber], details);
    }

    /// Posted physical inventory documents are immutable.
    void countRule(const ref Principal actor, const ref PhysicalInventory before, const ref PhysicalInventory after) {
        if (before.id.length && (before.status == CountStatus.posted || before.status == CountStatus.cancelled))
            ensureUnchanged(before, after);
    }

    /// Completed documents (confirmed tasks, posted counts) cannot be changed any more; re-saving is harmless.
    private static void ensureUnchanged(T)(const ref T before, const ref T after) {
        T a = before, b = after;
        a.modifiedBy = b.modifiedBy;
        a.modifiedAt = b.modifiedAt;
        if (a != b)
            throw new ConflictException("error.immutable", [T.entitySet, before.id, before.status.to!string]);
    }

    // --- Derivations ---------------------------------------------------------------------------

    /// Unit of measure from the product master when none was entered or the product changed.
    void unitDerivation(T)(const ref Principal actor, const ref T before, ref T after) {
        if (!after.productId.length || (before.id.length && before.productId == after.productId && after.unit.length))
            return;
        Product p;
        if (src.products.tryFind(after.tenantId, after.productId, p) && p.baseUnit.length
                && (!after.unit.length || after.unit == "EA"))
            after.unit = p.baseUnit;
    }

    /// Book quantity of a physical inventory document: the stock of the product (and batch) in the bin at creation.
    void bookQuantityDerivation(const ref Principal actor, const ref PhysicalInventory before, ref PhysicalInventory after) {
        if (before.id.length) {
            after.bookQuantity = before.bookQuantity;
            return;
        }
        double book = 0;
        foreach (s; src.stock.findAll(after.tenantId))
            if (s.storageBinId == after.storageBinId && s.productId == after.productId
                    && (!after.batch.length || s.batch == after.batch))
                book += s.quantity;
        after.bookQuantity = book;
    }

    // --- Postings (event handlers) -----------------------------------------------------------------

    /// Goods receipt: received quantity into the door bin, putaway tasks into storage bins (putaway strategy).
    WarehouseTask[] postGoodsReceipt(InboundDelivery d) {
        if (!d.productId.length || d.receivedQuantity <= 0)
            return null;
        if (d.doorBinId.length)
            postMove(d.tenantId, d.warehouseId, d.doorBinId, d.productId, d.batch, d.receivedQuantity, d.unit);
        if (!policy.autoCreateTasks)
            return null;

        Product product;
        if (!src.products.tryFind(d.tenantId, d.productId, product))
            return null;
        auto bins = src.bins.findAll(d.tenantId);
        auto stock = src.stock.findAll(d.tenantId);
        auto target = StockLedger.putawayBin(bins, stock, product, d.warehouseId, d.receivedQuantity);
        if (!target.length) {
            logWarn("putaway strategy found no bin for %s (%s %s) of delivery %s",
                product.productNumber, d.receivedQuantity, d.unit, d.deliveryNumber);
            return null;
        }
        WarehouseTask t;
        t.warehouseId = d.warehouseId;
        t.processType = ProcessType.putaway;
        t.productId = d.productId;
        t.batch = d.batch;
        t.quantity = d.receivedQuantity;
        t.unit = d.unit;
        t.sourceBinId = d.doorBinId;
        t.destinationBinId = target;
        t.inboundDeliveryId = d.id;
        t.queue = "INBOUND";
        return [createTask(d.tenantId, t)];
    }

    /// Picking start: picking tasks for the requested quantity (FIFO stock removal) unless tasks exist.
    WarehouseTask[] createPickingTasks(OutboundDelivery d) {
        if (!policy.autoCreateTasks || !d.productId.length || d.requestedQuantity <= 0)
            return null;
        foreach (t; src.tasks.findAll(d.tenantId))
            if (t.outboundDeliveryId == d.id && t.status != TaskStatus.cancelled)
                return null;
        auto proposals = StockLedger.removalProposals(src.bins.findAll(d.tenantId), src.stock.findAll(d.tenantId),
            d.productId, d.warehouseId, d.requestedQuantity - d.pickedQuantity);
        WarehouseTask[] created;
        double covered = 0;
        foreach (p; proposals) {
            WarehouseTask t;
            t.warehouseId = d.warehouseId;
            t.processType = ProcessType.picking;
            t.productId = d.productId;
            t.batch = p.batch;
            t.quantity = p.quantity;
            t.unit = d.unit;
            t.sourceBinId = p.binId;
            t.destinationBinId = d.stagingBinId;
            t.outboundDeliveryId = d.id;
            t.priority = d.priority;
            t.queue = "OUTBOUND";
            created ~= createTask(d.tenantId, t);
            covered += p.quantity;
        }
        if (covered < d.requestedQuantity - d.pickedQuantity)
            logWarn("delivery %s: only %s of %s %s available for picking", d.deliveryNumber, covered,
                d.requestedQuantity - d.pickedQuantity, d.unit);
        return created;
    }

    /// Confirmed task: stock movements, picking progress of the outbound delivery, putaway completion of the
    /// inbound delivery.
    void postTaskConfirmation(WarehouseTask t) {
        immutable qty = t.confirmedQuantity > 0 ? t.confirmedQuantity : t.quantity;
        foreach (move; StockLedger.movesOf(t))
            postMove(t.tenantId, t.warehouseId, move.binId, t.productId, t.batch, move.delta, t.unit);

        OutboundDelivery o;
        if (t.processType == ProcessType.picking && t.outboundDeliveryId.length
                && src.outbound.tryFind(t.tenantId, t.outboundDeliveryId, o)) {
            o.pickedQuantity = o.requestedQuantity > 0 ? min(o.pickedQuantity + qty, o.requestedQuantity) : o.pickedQuantity + qty;
            if (o.status == OutboundStatus.created) o.status = OutboundStatus.picking;
            if (o.status == OutboundStatus.picking && o.requestedQuantity > 0 && o.pickedQuantity >= o.requestedQuantity)
                o.status = OutboundStatus.picked;
            stamp(o);
            src.outbound.save(o);
        }

        InboundDelivery i;
        if (t.processType == ProcessType.putaway && t.inboundDeliveryId.length
                && src.inbound.tryFind(t.tenantId, t.inboundDeliveryId, i) && i.status == InboundStatus.received) {
            bool open;
            foreach (other; src.tasks.findAll(t.tenantId))
                if (other.inboundDeliveryId == i.id && other.processType == ProcessType.putaway
                        && other.status != TaskStatus.confirmed && other.status != TaskStatus.cancelled)
                    open = true;
            if (!open) {
                i.status = InboundStatus.putawayCompleted;
                stamp(i);
                src.inbound.save(i);
            }
        }
    }

    /// Goods issue: the picked quantity leaves the staging bin, the handling units of the delivery are shipped.
    void postGoodsIssue(OutboundDelivery d) {
        if (d.stagingBinId.length && d.pickedQuantity > 0)
            postMove(d.tenantId, d.warehouseId, d.stagingBinId, d.productId, "", -d.pickedQuantity, d.unit);
        foreach (hu; src.handlingUnits.findAll(d.tenantId)) {
            if (hu.outboundDeliveryId != d.id || hu.status == HandlingUnitStatus.shipped) continue;
            hu.status = HandlingUnitStatus.shipped;
            hu.storageBinId = "";
            stamp(hu);
            src.handlingUnits.save(hu);
        }
    }

    /// Posted count: the book stock of the product in the bin becomes the counted quantity.
    void postInventoryCount(PhysicalInventory c) {
        auto difference = c.countedQuantity - c.bookQuantity;
        if (difference != 0)
            postMove(c.tenantId, c.warehouseId, c.storageBinId, c.productId, c.batch, difference, c.unit);
        StorageBin bin;
        if (src.bins.tryFind(c.tenantId, c.storageBinId, bin)) {
            bin.lastCountDate = clock.nowIso()[0 .. 10];
            stamp(bin);
            src.bins.save(bin);
        }
    }

    /// Changes the unrestricted stock of a product in a bin. Removals consume quants oldest first and delete
    /// empty quants; receipts add to a matching quant or create one (best-before date from the shelf life).
    void postMove(TenantId tenant, string warehouseId, string binId, string productId, string batch, double delta,
        string unit) {
        if (!binId.length || !productId.length || delta == 0)
            return;
        auto quants = src.stock.findAll(tenant)
            .filter!(s => s.storageBinId == binId && s.productId == productId && s.status == StockStatus.unrestricted
                && (!batch.length || s.batch == batch))
            .array;
        quants.sort!((a, b) => a.goodsReceiptDate < b.goodsReceiptDate);

        if (delta < 0) {
            double open = -delta;
            foreach (q; quants) {
                if (open <= 0) break;
                immutable take = min(open, q.quantity);
                q.quantity -= take;
                open -= take;
                if (q.quantity <= 0) src.stock.remove(tenant, q.id);
                else { stamp(q); src.stock.save(q); }
            }
            if (open > 0)
                logWarn("stock of %s in bin %s was %s short", productId, binId, open);
            return;
        }

        foreach (q; quants) {
            if (q.batch != batch) continue;
            q.quantity += delta;
            stamp(q);
            src.stock.save(q);
            return;
        }
        StockItem q;
        q.id = ids.next(StockItem.entitySet);
        q.tenantId = tenant;
        q.warehouseId = warehouseId;
        q.storageBinId = binId;
        q.productId = productId;
        q.batch = batch;
        q.quantity = delta;
        q.unit = unit.length ? unit : "EA";
        q.goodsReceiptDate = clock.nowIso()[0 .. 10];
        Product p;
        if (src.products.tryFind(tenant, productId, p) && p.shelfLifeDays > 0)
            q.bestBeforeDate = clock.iso(clock.nowUnix() + p.shelfLifeDays * 86_400)[0 .. 10];
        q.createdBy = "system";
        q.createdAt = clock.nowIso();
        q.modifiedBy = q.createdBy;
        q.modifiedAt = q.createdAt;
        src.stock.save(q);
    }

    private WarehouseTask createTask(TenantId tenant, WarehouseTask t) {
        t.id = ids.next(WarehouseTask.entitySet);
        t.tenantId = tenant;
        t.createdBy = "system";
        t.createdAt = clock.nowIso();
        t.modifiedBy = t.createdBy;
        t.modifiedAt = t.createdAt;
        src.tasks.save(t);
        logInfo("warehouse task %s created: %s %s %s %s → %s", t.id, t.processType, t.quantity, t.unit,
            t.sourceBinId, t.destinationBinId);
        return t;
    }

    private void stamp(T)(ref T item) {
        item.modifiedBy = "system";
        item.modifiedAt = clock.nowIso();
    }

    private auto repo(T)() {
        static if (is(T == Warehouse)) return src.warehouses;
        else static if (is(T == StorageBin)) return src.bins;
        else static if (is(T == Product)) return src.products;
        else static assert(0, "no unique rule for " ~ T.stringof);
    }

    private static string fmt(double v) {
        return v == cast(long) v ? (cast(long) v).to!string : format("%.2f", v);
    }
}

/// JSON view of a goods issue readiness evaluation.
Json readinessView(const GoodsIssueReadiness r, bool allowPartial) {
    auto j = Json.emptyObject;
    j["tasks"] = r.tasks;
    j["openTasks"] = r.openTasks;
    j["requested"] = r.requested;
    j["picked"] = r.picked;
    j["pickedPercent"] = r.pickedPercent;
    j["handlingUnits"] = r.handlingUnits;
    j["unpackedHandlingUnits"] = r.unpackedHandlingUnits;
    j["allowPartial"] = allowPartial;
    j["ready"] = r.ready;
    auto blockers = Json.emptyArray;
    foreach (b; r.blockers) blockers ~= Json(b);
    j["blockers"] = blockers;
    auto warnings = Json.emptyArray;
    foreach (w; r.warnings) warnings ~= Json(w);
    j["warnings"] = warnings;
    return j;
}
