/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.mm.domain.services.inventory_ledger;

import std.algorithm : max;
import uim.platform.mm.domain.entities;
import uim.platform.mm.domain.enumerations;

@safe:

/// Quantity arithmetic of goods movements (pure business rules, no I/O):
/// received quantity of a purchase order, its receipt status, stock changes and the over-delivery check.
struct InventoryLedger {
    enum double epsilon = 1e-9;

    /// Net received quantity of an order: posted goods receipts minus posted returns to the vendor.
    static double receivedQuantity(const GoodsReceipt[] receipts, string orderId) pure {
        double total = 0;
        foreach (ref r; receipts) {
            if (r.purchaseOrderId != orderId || r.status != GoodsReceiptStatus.posted) continue;
            total += r.movementType == MovementType.goodsReceipt ? r.quantity : -r.quantity;
        }
        return max(0.0, total);
    }

    /// Receipt status of an order after its received quantity changed. Orders that are not in a receiving
    /// state (created, closed, cancelled) keep their status.
    static PurchaseOrderStatus receiptStatus(PurchaseOrderStatus current, double ordered, double received) pure {
        with (PurchaseOrderStatus) {
            if (current != released && current != partiallyReceived && current != received)
                return current;
            if (received <= epsilon)
                return released;
            return received + epsilon >= ordered ? PurchaseOrderStatus.received : partiallyReceived;
        }
    }

    /// Stock change of a goods movement: receipts add, returns remove; a reversal does the opposite.
    static double stockDelta(const ref GoodsReceipt r, bool reversal) pure {
        immutable sign = r.movementType == MovementType.goodsReceipt ? 1.0 : -1.0;
        return (reversal ? -sign : sign) * r.quantity;
    }

    /// Available quantity of a stock type.
    static double available(const ref StockItem s, StockType type) pure {
        final switch (type) {
        case StockType.unrestricted: return s.unrestrictedQuantity;
        case StockType.qualityInspection: return s.qualityInspectionQuantity;
        case StockType.blocked: return s.blockedQuantity;
        }
    }

    /// Books a quantity change into a stock type. Returns false (and leaves the stock unchanged) if the
    /// stock would become negative.
    static bool book(ref StockItem s, StockType type, double delta) pure {
        immutable next = available(s, type) + delta;
        if (next < -epsilon) return false;
        immutable value = next < 0 ? 0 : next;
        final switch (type) {
        case StockType.unrestricted: s.unrestrictedQuantity = value; break;
        case StockType.qualityInspection: s.qualityInspectionQuantity = value; break;
        case StockType.blocked: s.blockedQuantity = value; break;
        }
        return true;
    }

    /// Total stock of an item over all stock types.
    static double total(const ref StockItem s) pure {
        return s.unrestrictedQuantity + s.qualityInspectionQuantity + s.blockedQuantity;
    }

    /// True if receiving `quantity` more exceeds the ordered quantity by more than the tolerance (percent).
    static bool exceedsOrder(double ordered, double received, double quantity, double tolerancePercent) pure {
        return received + quantity > ordered * (1 + tolerancePercent / 100) + epsilon;
    }

    /// Open (not yet received) quantity of an order.
    static double openQuantity(const ref PurchaseOrder o) pure {
        return max(0.0, o.quantity - o.receivedQuantity);
    }
}

unittest {
    GoodsReceipt a, b, c;
    a.purchaseOrderId = b.purchaseOrderId = c.purchaseOrderId = "PO-1";
    a.quantity = 40;
    b.quantity = 25;
    c.quantity = 5;
    c.movementType = MovementType.returnToVendor;
    b.status = GoodsReceiptStatus.reversed;
    assert(InventoryLedger.receivedQuantity([a, b, c], "PO-1") == 35);
    assert(InventoryLedger.receivedQuantity([a, b, c], "PO-2") == 0);

    with (PurchaseOrderStatus) {
        assert(InventoryLedger.receiptStatus(released, 100, 35) == partiallyReceived);
        assert(InventoryLedger.receiptStatus(partiallyReceived, 100, 100) == received);
        assert(InventoryLedger.receiptStatus(received, 100, 0) == released);
        assert(InventoryLedger.receiptStatus(closed, 100, 35) == closed);
        assert(InventoryLedger.receiptStatus(created, 100, 35) == created);
    }

    assert(InventoryLedger.stockDelta(a, false) == 40 && InventoryLedger.stockDelta(a, true) == -40);
    assert(InventoryLedger.stockDelta(c, false) == -5);

    StockItem s;
    assert(InventoryLedger.book(s, StockType.unrestricted, 10));
    assert(!InventoryLedger.book(s, StockType.unrestricted, -11));
    assert(s.unrestrictedQuantity == 10);
    assert(InventoryLedger.book(s, StockType.blocked, 2) && InventoryLedger.total(s) == 12);

    assert(!InventoryLedger.exceedsOrder(100, 90, 20, 10));
    assert(InventoryLedger.exceedsOrder(100, 90, 21, 10));
    assert(InventoryLedger.exceedsOrder(100, 0, 101, 0));
}
