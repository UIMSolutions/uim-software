/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.application.usecases.procurement_operations;

import std.algorithm : canFind, max;
import std.conv : to;
import std.format : format;
import std.math : round;
import std.string : strip;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.siem.application.dtos;
import uim.platform.siem.application.services;
import uim.platform.siem.domain;
import uim.platform.siem.ports;

@safe:

/// Repositories the procurement and inventory processes read from and post to.
struct ProcurementSources {
    IRepository!Plant plants;
    IRepository!StorageLocation storageLocations;
    IRepository!Material materials;
    IRepository!Vendor vendors;
    IRepository!PurchasingInfoRecord infoRecords;
    IRepository!PurchaseRequisition requisitions;
    IRepository!PurchaseOrder orders;
    IRepository!GoodsReceipt receipts;
    IRepository!StockItem stock;
}

/// Process settings (configuration "procurement").
struct ProcurementPolicy {
    double overdeliveryTolerance = 10;      /// percent above the ordered quantity a goods receipt may deliver
    bool requireReleasedRequisition = true; /// only released requisitions can be converted into purchase orders
    bool requireInfoRecord = false;         /// purchase orders can only be released with a valid info record
    bool closeRequisitionWithOrder = true;  /// closing the purchase order closes its requisition
}

/// Cross-aggregate rules and system postings of procurement and inventory management:
///
/// * rules (checked before a change is saved): unique keys, active plants / materials / vendors for
///   requisitions and orders, released orders for goods receipts, over-delivery tolerance, available stock for
///   returns and reversals, open storage locations of the order's plant;
/// * derivations: document numbers, units of measure, prices / currency / purchasing organization from the
///   info record, order values, references copied from the purchase order, protection of system quantities;
/// * postings (triggered by domain events after a change): stock and received quantity of goods receipts,
///   receipt status of the order, requisition follow-up of cancelled, deleted and closed orders;
/// * actions: conversion of a requisition into a purchase order, stock overview of a material.
class ProcurementOperationsUseCase {
    private ProcurementSources src;
    private ProcurementPolicy policy;
    private IManageEntities!PurchaseOrder orderUseCase;
    private IClock clock;
    private IIdGenerator ids;

    this(ProcurementSources src, ProcurementPolicy policy, IClock clock, IIdGenerator ids) {
        this.src = src;
        this.policy = policy;
        this.clock = clock;
        this.ids = ids;
    }

    /// The purchase order interactor used by the conversion (composition root).
    void useOrders(IManageEntities!PurchaseOrder orders) {
        this.orderUseCase = orders;
    }

    const(ProcurementPolicy) settings() const {
        return policy;
    }

    // --- Actions and queries -------------------------------------------------------------------

    /// Converts a requisition into a purchase order (POST /api/v1/siem/purchase-requisitions/:id/convert).
    /// The vendor comes from the payload, the requisition's desired vendor or the only valid info record;
    /// price, currency and purchasing organization default from the info record. The order runs through the
    /// purchase order interactor, so all its rules apply; the requisition is then marked converted.
    PurchaseOrder convertRequisition(const ref Principal actor, string requisitionId, Json overrides) @trusted {
        requireScope(actor, Scope.Edit);
        PurchaseRequisition r;
        if (!src.requisitions.tryFind(actor.tenantId, requisitionId, r))
            throw new NotFoundException(PurchaseRequisition.entitySet, requisitionId);
        immutable convertible = r.status == RequisitionStatus.released
            || (!policy.requireReleasedRequisition && r.status == RequisitionStatus.open);
        if (!convertible)
            throw new ConflictException("error.requisitionNotConvertible", [r.requisitionNumber, r.status.to!string]);

        if (overrides.type != Json.Type.object) overrides = Json.emptyObject;
        string vendorId = text(overrides, "vendorId");
        if (!vendorId.length) vendorId = r.desiredVendorId;
        if (!vendorId.length) vendorId = soleVendor(r.tenantId, r.materialId, r.plantId);
        if (!vendorId.length)
            throw new ValidationException([FieldError("vendorId", "validation.vendorRequired")]);

        auto payload = Json.emptyObject;
        foreach (key; ["id", "orderNumber", "netPrice", "currency", "purchasingOrg", "deliveryDate", "storageLocationId", "notes"])
            if (auto v = key in overrides) payload[key] = *v;
        payload["vendorId"] = vendorId;
        payload["materialId"] = r.materialId;
        payload["plantId"] = r.plantId;
        payload["quantity"] = r.quantity;
        payload["unit"] = r.unit;
        payload["requisitionId"] = r.id;
        if (!text(payload, "storageLocationId").length && r.storageLocationId.length)
            payload["storageLocationId"] = r.storageLocationId;
        if (!text(payload, "deliveryDate").length && r.requiredDate.length)
            payload["deliveryDate"] = r.requiredDate;
        if (!text(payload, "notes").length && r.notes.length)
            payload["notes"] = r.notes;

        auto order = orderUseCase.create(actor, payload);
        r.status = RequisitionStatus.converted;
        r.purchaseOrderId = order.id;
        r.modifiedBy = actor.username;
        r.modifiedAt = clock.nowIso();
        src.requisitions.save(r);
        logInfo("requisition %s converted into purchase order %s", r.requisitionNumber, order.orderNumber);
        return order;
    }

    /// Stock overview of a material (GET /api/v1/siem/materials/:id/stock): stock per storage location and
    /// stock type, totals, open purchase order quantity and the reorder point check.
    Json materialStock(const ref Principal actor, string materialId) {
        requireScope(actor, Scope.Display);
        Material m;
        if (!src.materials.tryFind(actor.tenantId, materialId, m))
            throw new NotFoundException(Material.entitySet, materialId);

        string[string] locationNames;
        foreach (l; src.storageLocations.findAll(actor.tenantId))
            locationNames[l.id] = l.storageLocationCode ~ " · " ~ l.name;

        double unrestricted = 0, inspection = 0, blocked = 0;
        auto locations = Json.emptyArray;
        foreach (s; src.stock.findAll(actor.tenantId)) {
            if (s.materialId != materialId) continue;
            unrestricted += s.unrestrictedQuantity;
            inspection += s.qualityInspectionQuantity;
            blocked += s.blockedQuantity;
            auto j = Json.emptyObject;
            j["stockItemId"] = s.id;
            j["plantId"] = s.plantId;
            j["storageLocationId"] = s.storageLocationId;
            j["storageLocation"] = locationNames.get(s.storageLocationId, s.storageLocationId);
            j["unrestrictedQuantity"] = s.unrestrictedQuantity;
            j["qualityInspectionQuantity"] = s.qualityInspectionQuantity;
            j["blockedQuantity"] = s.blockedQuantity;
            j["lastMovementAt"] = s.lastMovementAt;
            locations ~= j;
        }
        immutable open = openOrderQuantity(actor.tenantId, materialId);

        auto j = Json.emptyObject;
        j["materialId"] = m.id;
        j["materialNumber"] = m.materialNumber;
        j["name"] = m.name;
        j["unit"] = m.baseUnit;
        j["unrestrictedQuantity"] = unrestricted;
        j["qualityInspectionQuantity"] = inspection;
        j["blockedQuantity"] = blocked;
        j["totalQuantity"] = unrestricted + inspection + blocked;
        j["openOrderQuantity"] = open;
        j["reorderPoint"] = m.reorderPoint;
        j["safetyStock"] = m.safetyStock;
        j["belowReorderPoint"] = isBelowReorderPoint(m, unrestricted);
        j["stockValue"] = (unrestricted + inspection + blocked) * m.standardPrice;
        j["currency"] = m.currency;
        j["locations"] = locations;
        return j;
    }

    /// Unrestricted stock of a material over all storage locations.
    double unrestrictedStock(TenantId tenant, string materialId) {
        double total = 0;
        foreach (s; src.stock.findAll(tenant))
            if (s.materialId == materialId) total += s.unrestrictedQuantity;
        return total;
    }

    /// Quantity still to be delivered by released purchase orders of a material.
    double openOrderQuantity(TenantId tenant, string materialId) {
        double total = 0;
        foreach (o; src.orders.findAll(tenant))
            if (o.materialId == materialId && isReceiving(o.status))
                total += InventoryLedger.openQuantity(o);
        return total;
    }

    static bool isBelowReorderPoint(const ref Material m, double unrestricted) pure {
        return m.status == MaterialStatus.active && m.reorderPoint > 0 && unrestricted < m.reorderPoint;
    }

    static bool isReceiving(PurchaseOrderStatus s) pure nothrow {
        return s == PurchaseOrderStatus.released || s == PurchaseOrderStatus.partiallyReceived;
    }

    // --- Rules -------------------------------------------------------------------------------------

    /// Business keys are unique: plant code, material and vendor number per tenant; storage location code per
    /// plant; document numbers per tenant.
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

    /// One stock item per material and storage location.
    void stockRule(const ref Principal actor, const ref StockItem before, const ref StockItem after) {
        foreach (other; src.stock.findAll(after.tenantId))
            if (other.id != after.id && other.materialId == after.materialId
                    && other.storageLocationId == after.storageLocationId)
                throw new ConflictException("error.duplicateStock", [after.materialId, after.storageLocationId]);
    }

    /// Requisitions need an active material and plant; "converted" is only set by the conversion.
    void requisitionRule(const ref Principal actor, const ref PurchaseRequisition before, const ref PurchaseRequisition after) {
        immutable entered = before.id.length == 0 || before.status != after.status;
        if (entered && (after.status == RequisitionStatus.open || after.status == RequisitionStatus.released)) {
            requireMaterialActive(after.tenantId, after.materialId);
            requirePlantActive(after.tenantId, after.plantId);
        }
        if (entered && after.status == RequisitionStatus.converted && !after.purchaseOrderId.length)
            throw new ConflictException("error.convertViaAction", [after.requisitionNumber]);
    }

    /// Orders need an active vendor, material and plant (at creation and release), optionally an info record;
    /// the receipt states follow the goods receipts; the quantity cannot drop below the received quantity.
    void orderRule(const ref Principal actor, const ref PurchaseOrder before, const ref PurchaseOrder after) {
        immutable isNew = before.id.length == 0;
        immutable entered = isNew || before.status != after.status;
        if (entered && (after.status == PurchaseOrderStatus.created || after.status == PurchaseOrderStatus.released)) {
            Vendor v;
            if (src.vendors.tryFind(after.tenantId, after.vendorId, v) && v.status != VendorStatus.active)
                throw new ConflictException("error.vendorBlocked", [v.vendorNumber, v.status.to!string]);
            requireMaterialActive(after.tenantId, after.materialId);
            requirePlantActive(after.tenantId, after.plantId);
        }
        if (entered && after.status == PurchaseOrderStatus.released && policy.requireInfoRecord) {
            PurchasingInfoRecord ir;
            if (!findInfoRecord(after.tenantId, after.materialId, after.vendorId, after.plantId, ir))
                throw new ConflictException("error.noInfoRecord", [after.materialId, after.vendorId]);
        }
        if (!isNew && entered && (after.status == PurchaseOrderStatus.partiallyReceived
                || after.status == PurchaseOrderStatus.received)) {
            immutable expected = InventoryLedger.receiptStatus(PurchaseOrderStatus.released, after.quantity, after.receivedQuantity);
            if (expected != after.status)
                throw new ConflictException("error.receiptStatusManual", [after.status.to!string]);
        }
        if (after.quantity + InventoryLedger.epsilon < after.receivedQuantity)
            throw new ValidationException([FieldError("quantity", "validation.belowReceived", [fmt(after.receivedQuantity)])]);
        if (after.storageLocationId.length)
            requireLocationOfPlant(after.tenantId, after.storageLocationId, after.plantId, false);
    }

    /// Goods receipts reference a released order, stay within the over-delivery tolerance, post into an open
    /// storage location of the order's plant; returns and reversals need the stock they take away.
    void receiptRule(const ref Principal actor, const ref GoodsReceipt before, const ref GoodsReceipt after) {
        PurchaseOrder o;
        if (!src.orders.tryFind(after.tenantId, after.purchaseOrderId, o))
            return; // the reference check reports it
        if (before.id.length) {
            if (after.status == GoodsReceiptStatus.reversed && before.status != after.status) {
                if (o.status == PurchaseOrderStatus.closed || o.status == PurchaseOrderStatus.cancelled)
                    throw new ConflictException("error.orderLocked", [o.orderNumber, o.status.to!string]);
                requireStock(after, InventoryLedger.stockDelta(after, true));
            }
            return;
        }
        // received orders still take deliveries within the over-delivery tolerance and returns
        if (o.status != PurchaseOrderStatus.released && o.status != PurchaseOrderStatus.partiallyReceived
                && o.status != PurchaseOrderStatus.received)
            throw new ConflictException("error.orderNotReleased", [o.orderNumber, o.status.to!string]);
        if (!after.storageLocationId.length)
            throw new ValidationException([FieldError("storageLocationId", "validation.required")]);
        requireLocationOfPlant(after.tenantId, after.storageLocationId, o.plantId, true);
        if (after.movementType == MovementType.goodsReceipt) {
            if (InventoryLedger.exceedsOrder(o.quantity, o.receivedQuantity, after.quantity, policy.overdeliveryTolerance))
                throw new ValidationException([FieldError("quantity", "validation.overdelivery",
                    [fmt(policy.overdeliveryTolerance), fmt(o.quantity), fmt(o.receivedQuantity)])]);
        } else {
            if (after.quantity > o.receivedQuantity + InventoryLedger.epsilon)
                throw new ValidationException([FieldError("quantity", "validation.returnExceedsReceipt", [fmt(o.receivedQuantity)])]);
            requireStock(after, InventoryLedger.stockDelta(after, false));
        }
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

    /// Requisition number (defaults to the key), requester (the creating user), conversion reference (system).
    void requisitionDerivation(const ref Principal actor, const ref PurchaseRequisition before, ref PurchaseRequisition after) {
        if (!after.requisitionNumber.strip.length) after.requisitionNumber = after.id;
        if (!after.requestedBy.strip.length) after.requestedBy = actor.username;
        after.purchaseOrderId = before.purchaseOrderId;
    }

    /// Order number, received quantity (system), defaults from the info record (price, currency, purchasing
    /// organization, delivery date from the lead time), the plant and the requisition; the net value.
    void orderDerivation(const ref Principal actor, const ref PurchaseOrder before, ref PurchaseOrder after) {
        after.receivedQuantity = before.receivedQuantity;
        if (!after.orderNumber.strip.length) after.orderNumber = after.id;
        immutable sourceChanged = before.id.length == 0 || before.materialId != after.materialId
            || before.vendorId != after.vendorId || before.plantId != after.plantId;
        PurchasingInfoRecord ir;
        if (sourceChanged && findInfoRecord(after.tenantId, after.materialId, after.vendorId, after.plantId, ir)) {
            if (after.netPrice <= 0) {
                after.netPrice = ir.netPrice;
                if (ir.currency.length) after.currency = ir.currency;
            }
            if (!after.purchasingOrg.length) after.purchasingOrg = ir.purchasingOrg;
            if (!after.deliveryDate.length && ir.leadTimeDays > 0)
                after.deliveryDate = clock.iso(clock.nowUnix() + ir.leadTimeDays * 86_400)[0 .. 10];
        }
        Plant p;
        if (!after.purchasingOrg.length && src.plants.tryFind(after.tenantId, after.plantId, p))
            after.purchasingOrg = p.purchasingOrg;
        PurchaseRequisition r;
        if (!after.storageLocationId.length && after.requisitionId.length
                && src.requisitions.tryFind(after.tenantId, after.requisitionId, r))
            after.storageLocationId = r.storageLocationId;
        after.netValue = round(after.quantity * after.netPrice * 100) / 100;
    }

    /// Material, plant, unit and default storage location of a goods receipt come from its purchase order;
    /// the posting date defaults to today. Posted values are immutable.
    void receiptDerivation(const ref Principal actor, const ref GoodsReceipt before, ref GoodsReceipt after) {
        if (before.id.length) {
            after.purchaseOrderId = before.purchaseOrderId;
            after.materialId = before.materialId;
            after.plantId = before.plantId;
            after.storageLocationId = before.storageLocationId;
            return;
        }
        if (!after.documentNumber.strip.length) after.documentNumber = after.id;
        if (!after.postingDate.length) after.postingDate = clock.nowIso()[0 .. 10];
        PurchaseOrder o;
        if (!src.orders.tryFind(after.tenantId, after.purchaseOrderId, o))
            return;
        after.materialId = o.materialId;
        after.plantId = o.plantId;
        after.unit = o.unit;
        if (!after.storageLocationId.length) after.storageLocationId = o.storageLocationId;
    }

    /// Plant and unit of a stock item from its storage location and material; manual quantity changes are
    /// inventory adjustments and update the last movement.
    void stockDerivation(const ref Principal actor, const ref StockItem before, ref StockItem after) {
        StorageLocation l;
        if (after.storageLocationId.length && src.storageLocations.tryFind(after.tenantId, after.storageLocationId, l))
            after.plantId = l.plantId;
        Material m;
        if (src.materials.tryFind(after.tenantId, after.materialId, m) && m.baseUnit.length)
            after.unit = m.baseUnit;
        if (before.id.length == 0 || before.unrestrictedQuantity != after.unrestrictedQuantity
                || before.qualityInspectionQuantity != after.qualityInspectionQuantity
                || before.blockedQuantity != after.blockedQuantity)
            after.lastMovementAt = clock.nowIso();
        else
            after.lastMovementAt = before.lastMovementAt;
    }

    // --- Postings (event handlers) -----------------------------------------------------------------

    /// Posted, reversed or deleted goods receipt: books the stock and re-computes the received quantity and
    /// receipt status of the purchase order from all posted receipts.
    void postReceipt(GoodsReceipt r, bool reversal) {
        bookStock(r, InventoryLedger.stockDelta(r, reversal), r.postedBy);
        rollUpOrder(r.tenantId, r.purchaseOrderId);
    }

    /// Cancelled or deleted order: its requisition is released again for a new conversion.
    void orderWithdrawn(PurchaseOrder o) {
        PurchaseRequisition r;
        if (!o.requisitionId.length || !src.requisitions.tryFind(o.tenantId, o.requisitionId, r)
                || r.purchaseOrderId != o.id || r.status != RequisitionStatus.converted)
            return;
        r.status = RequisitionStatus.released;
        r.purchaseOrderId = "";
        stamp(r);
        src.requisitions.save(r);
        logInfo("requisition %s released again: purchase order %s withdrawn", r.requisitionNumber, o.orderNumber);
    }

    /// Closed order: its converted requisition is closed as well.
    void orderClosed(PurchaseOrder o) {
        PurchaseRequisition r;
        if (!policy.closeRequisitionWithOrder || !o.requisitionId.length
                || !src.requisitions.tryFind(o.tenantId, o.requisitionId, r) || r.status != RequisitionStatus.converted)
            return;
        r.status = RequisitionStatus.closed;
        stamp(r);
        src.requisitions.save(r);
    }

    private void bookStock(const ref GoodsReceipt r, double delta, string actor) {
        StockItem s;
        bool found;
        foreach (x; src.stock.findAll(r.tenantId))
            if (x.materialId == r.materialId && x.storageLocationId == r.storageLocationId) {
                s = x;
                found = true;
                break;
            }
        if (!found) {
            if (delta <= 0) {
                logWarn("goods movement %s: no stock of %s in %s to take %s from", r.id, r.materialId,
                    r.storageLocationId, -delta);
                return;
            }
            s.id = ids.next(StockItem.entitySet);
            s.tenantId = r.tenantId;
            s.materialId = r.materialId;
            s.plantId = r.plantId;
            s.storageLocationId = r.storageLocationId;
            s.unit = r.unit;
            s.createdBy = actor.length ? actor : "system";
            s.createdAt = clock.nowIso();
        }
        if (!InventoryLedger.book(s, r.stockType, delta)) {
            // checked by the rules; a concurrent change may still take the stock away
            logWarn("goods movement %s: stock of %s in %s too low, booked to zero", r.id, r.materialId, r.storageLocationId);
            InventoryLedger.book(s, r.stockType, -InventoryLedger.available(s, r.stockType));
        }
        s.lastMovementAt = clock.nowIso();
        s.modifiedBy = actor.length ? actor : "system";
        s.modifiedAt = s.lastMovementAt;
        src.stock.save(s);
    }

    private void rollUpOrder(TenantId tenant, string orderId) {
        PurchaseOrder o;
        if (!orderId.length || !src.orders.tryFind(tenant, orderId, o))
            return;
        immutable received = InventoryLedger.receivedQuantity(src.receipts.findAll(tenant), orderId);
        immutable status = InventoryLedger.receiptStatus(o.status, o.quantity, received);
        if (o.receivedQuantity == received && o.status == status)
            return;
        o.receivedQuantity = received;
        o.status = status;
        stamp(o);
        src.orders.save(o);
    }

    private void requireStock(const ref GoodsReceipt r, double delta) {
        if (delta >= 0) return;
        double available = 0;
        foreach (s; src.stock.findAll(r.tenantId))
            if (s.materialId == r.materialId && s.storageLocationId == r.storageLocationId)
                available = InventoryLedger.available(s, r.stockType);
        if (available + delta < -InventoryLedger.epsilon)
            throw new ConflictException("error.insufficientStock", [r.materialId, r.storageLocationId, fmt(available), r.unit]);
    }

    private void requireMaterialActive(TenantId tenant, string materialId) {
        Material m;
        if (src.materials.tryFind(tenant, materialId, m) && m.status != MaterialStatus.active)
            throw new ConflictException("error.materialBlocked", [m.materialNumber, m.status.to!string]);
    }

    private void requirePlantActive(TenantId tenant, string plantId) {
        Plant p;
        if (src.plants.tryFind(tenant, plantId, p) && p.status != PlantStatus.active)
            throw new ConflictException("error.plantInactive", [p.plantCode]);
    }

    private void requireLocationOfPlant(TenantId tenant, string locationId, string plantId, bool forPosting) {
        StorageLocation l;
        if (!src.storageLocations.tryFind(tenant, locationId, l))
            return;
        if (plantId.length && l.plantId != plantId)
            throw new ValidationException([FieldError("storageLocationId", "validation.storageLocationPlant",
                [l.storageLocationCode])]);
        if (forPosting && l.status != StorageLocationStatus.active)
            throw new ConflictException("error.storageLocationBlocked", [l.storageLocationCode]);
    }

    /// Valid info record of a material and vendor; a plant-specific record wins over a general one.
    bool findInfoRecord(TenantId tenant, string materialId, string vendorId, string plantId, out PurchasingInfoRecord found) {
        immutable today = clock.nowIso()[0 .. 10];
        bool any;
        foreach (ir; src.infoRecords.findAll(tenant)) {
            if (ir.materialId != materialId || ir.vendorId != vendorId || ir.status != InfoRecordStatus.active) continue;
            if (ir.validTo.length && ir.validTo < today) continue;
            if (ir.plantId.length && ir.plantId != plantId) continue;
            if (!any || (ir.plantId.length && !found.plantId.length)) {
                found = ir;
                any = true;
            }
        }
        return any;
    }

    /// Vendor of the only valid info record of a material (and plant); empty if there is none or several.
    private string soleVendor(TenantId tenant, string materialId, string plantId) {
        immutable today = clock.nowIso()[0 .. 10];
        string vendor;
        foreach (ir; src.infoRecords.findAll(tenant)) {
            if (ir.materialId != materialId || ir.status != InfoRecordStatus.active) continue;
            if ((ir.validTo.length && ir.validTo < today) || (ir.plantId.length && ir.plantId != plantId)) continue;
            if (vendor.length && vendor != ir.vendorId) return "";
            vendor = ir.vendorId;
        }
        return vendor;
    }

    private void stamp(T)(ref T item) {
        item.modifiedBy = "system";
        item.modifiedAt = clock.nowIso();
    }

    private auto repo(T)() {
        static if (is(T == Plant)) return src.plants;
        else static if (is(T == StorageLocation)) return src.storageLocations;
        else static if (is(T == Material)) return src.materials;
        else static if (is(T == Vendor)) return src.vendors;
        else static if (is(T == PurchaseRequisition)) return src.requisitions;
        else static if (is(T == PurchaseOrder)) return src.orders;
        else static if (is(T == GoodsReceipt)) return src.receipts;
        else static assert(0, "no repository for " ~ T.stringof);
    }

    private static string text(Json j, string key) @trusted {
        auto p = key in j;
        return p !is null && p.type == Json.Type.string ? p.get!string.strip : "";
    }

    static string fmt(double v) {
        return v == cast(long) v ? (cast(long) v).to!string : format("%.2f", v);
    }
}
