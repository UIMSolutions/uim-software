/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.application.usecases.overview;

import std.algorithm : canFind, count, filter, min, sort;
import std.array : array;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.siem.application.services;
import uim.platform.siem.application.usecases.procurement_operations;
import uim.platform.siem.domain;
import uim.platform.siem.ports;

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
    Attention("overdueDeliveries", "purchase-orders", "", "Error", "sap-icon://lateness"),
    Attention("belowReorderPoint", "materials", "", "Error", "sap-icon://alert"),
    Attention("ordersToRelease", "purchase-orders", "created", "Warning", "sap-icon://approvals"),
    Attention("requisitionsToRelease", "purchase-requisitions", "open", "Warning", "sap-icon://request"),
    Attention("requisitionsToConvert", "purchase-requisitions", "released", "Warning", "sap-icon://sales-order"),
    Attention("stockInQualityInspection", "stock-items", "", "Warning", "sap-icon://inspection"),
    Attention("blockedStock", "stock-items", "", "Warning", "sap-icon://locked"),
    Attention("expiredInfoRecords", "purchasing-info-records", "active", "Warning", "sap-icon://past"),
    Attention("blockedVendors", "vendors", "blocked", "Information", "sap-icon://supplier"),
];

/// Launchpad overview (procurement and inventory monitor): tile KPIs, exceptions that need attention,
/// procurement figures, the next deliveries due and the materials to reorder.
class OverviewUseCase {
    private KpiSource[] tiles;
    private ProcurementSources src;
    private ProcurementOperationsUseCase operations;
    private IClock clock;

    this(KpiSource[] tiles, ProcurementSources src, ProcurementOperationsUseCase operations, IClock clock) {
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
        auto requisitions = src.requisitions.findAll(tenant);
        auto receipts = src.receipts.findAll(tenant);
        auto stock = src.stock.findAll(tenant);
        auto materials = src.materials.findAll(tenant);

        double[string] unrestrictedOf;
        foreach (ref s; stock) unrestrictedOf[s.materialId] += s.unrestrictedQuantity;
        auto toReorder = materials.filter!(m => ProcurementOperationsUseCase.isBelowReorderPoint(m,
            unrestrictedOf.get(m.id, 0))).array;

        auto alerts = Json.emptyObject;
        alerts["overdueDeliveries"] = cast(long) orders.count!(o => isOverdue(o, today));
        alerts["belowReorderPoint"] = cast(long) toReorder.length;
        alerts["ordersToRelease"] = cast(long) orders.count!(o => o.status == PurchaseOrderStatus.created);
        alerts["requisitionsToRelease"] = cast(long) requisitions.count!(r => r.status == RequisitionStatus.open);
        alerts["requisitionsToConvert"] = cast(long) requisitions.count!(r => r.status == RequisitionStatus.released);
        alerts["stockInQualityInspection"] = cast(long) stock.count!(s => s.qualityInspectionQuantity > 0);
        alerts["blockedStock"] = cast(long) stock.count!(s => s.blockedQuantity > 0);
        alerts["expiredInfoRecords"] = cast(long) src.infoRecords.findAll(tenant)
            .count!(i => i.status == InfoRecordStatus.active && i.validTo.length && i.validTo < today);
        alerts["blockedVendors"] = cast(long) src.vendors.findAll(tenant).count!(v => v.status == VendorStatus.blocked);

        // Procurement figures: open order value per currency, today's receipts, on-time delivery, stock value.
        auto performance = Json.emptyObject;
        double[string] openValue, stockValue;
        long openOrders;
        foreach (ref o; orders) {
            if (!ProcurementOperationsUseCase.isReceiving(o.status) && o.status != PurchaseOrderStatus.created) continue;
            openOrders++;
            openValue[o.currency] += InventoryLedger.openQuantity(o) * o.netPrice;
        }
        Material[string] materialById;
        foreach (ref m; materials) materialById[m.id] = m;
        foreach (ref s; stock)
            if (auto m = s.materialId in materialById)
                stockValue[m.currency] += InventoryLedger.total(s) * m.standardPrice;
        PurchaseOrder[string] orderById;
        foreach (ref o; orders) orderById[o.id] = o;
        long receiptsToday, returnsToday, timed, onTime;
        foreach (ref r; receipts) {
            if (r.status != GoodsReceiptStatus.posted) continue;
            if (r.postingDate == today) {
                if (r.movementType == MovementType.goodsReceipt) receiptsToday++;
                else returnsToday++;
            }
            if (r.movementType != MovementType.goodsReceipt) continue;
            if (auto o = r.purchaseOrderId in orderById) {
                if (!o.deliveryDate.length || !r.postingDate.length) continue;
                timed++;
                if (r.postingDate <= o.deliveryDate) onTime++;
            }
        }
        performance["openOrders"] = openOrders;
        performance["openOrderValue"] = amounts(openValue);
        performance["stockValue"] = amounts(stockValue);
        performance["receiptsToday"] = receiptsToday;
        performance["returnsToday"] = returnsToday;
        performance["onTimeDelivery"] = timed ? 100.0 * onTime / timed : 100.0;
        performance["stockItems"] = cast(long) stock.length;
        performance["requisitionsOpen"] = cast(long) requisitions.count!(r => r.status == RequisitionStatus.open
            || r.status == RequisitionStatus.released);

        // Next deliveries due.
        auto due = orders.filter!(o => ProcurementOperationsUseCase.isReceiving(o.status)).array;
        due.sort!((a, b) => a.deliveryDate != b.deliveryDate ? a.deliveryDate < b.deliveryDate : a.orderNumber < b.orderNumber);
        auto deliveries = Json.emptyArray;
        foreach (o; due.length > 6 ? due[0 .. 6] : due) {
            auto j = Json.emptyObject;
            j["id"] = o.id;
            j["orderNumber"] = o.orderNumber;
            j["vendorId"] = o.vendorId;
            j["materialId"] = o.materialId;
            j["quantity"] = o.quantity;
            j["receivedQuantity"] = o.receivedQuantity;
            j["receivedPercent"] = o.quantity > 0 ? min(100.0, 100.0 * o.receivedQuantity / o.quantity) : 0.0;
            j["unit"] = o.unit;
            j["deliveryDate"] = o.deliveryDate;
            j["overdue"] = isOverdue(o, today);
            j["status"] = o.status.to!string;
            deliveries ~= j;
        }

        // Materials to reorder (largest shortfall first).
        toReorder.sort!((a, b) => a.reorderPoint - unrestrictedOf.get(a.id, 0) > b.reorderPoint - unrestrictedOf.get(b.id, 0));
        auto reorder = Json.emptyArray;
        foreach (m; toReorder.length > 6 ? toReorder[0 .. 6] : toReorder) {
            auto j = Json.emptyObject;
            j["id"] = m.id;
            j["materialNumber"] = m.materialNumber;
            j["name"] = m.name;
            j["unrestrictedQuantity"] = unrestrictedOf.get(m.id, 0);
            j["reorderPoint"] = m.reorderPoint;
            j["safetyStock"] = m.safetyStock;
            j["openOrderQuantity"] = operations.openOrderQuantity(tenant, m.id);
            j["unit"] = m.baseUnit;
            reorder ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = alerts;
        j["performance"] = performance;
        j["deliveries"] = deliveries;
        j["reorder"] = reorder;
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

    private static bool isOverdue(const ref PurchaseOrder o, string today) pure {
        return o.deliveryDate.length && o.deliveryDate < today && ProcurementOperationsUseCase.isReceiving(o.status);
    }

    private static Json amounts(double[string] byCurrency) @trusted {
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
}
