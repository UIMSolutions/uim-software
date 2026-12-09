/* global QUnit */
sap.ui.define([
    "uim/siem/model/formatter",
    "uim/siem/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.PurchaseOrderStatus.partiallyReceived": "Partially received", "field.name": "Name", "field.status": "Status",
            "field.stock-items.unrestrictedQuantity": "Unrestricted stock", "field.quantity": "Quantity", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("received", "PurchaseOrderStatus"), "Success");
        assert.strictEqual(formatter.statusState("created", "PurchaseOrderStatus"), "Warning");
        assert.strictEqual(formatter.statusState("blocked", "VendorStatus"), "Error");
        assert.strictEqual(formatter.statusState("blocked", "StockType"), "Error");
        assert.strictEqual(formatter.statusState("qualityInspection", "StockType"), "Warning");
        assert.strictEqual(formatter.statusState("expired", "InfoRecordStatus"), "Warning");
        assert.strictEqual(formatter.statusState("open", "RequisitionStatus"), "Warning");
        assert.strictEqual(formatter.statusState("urgent", "Priority"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "PurchaseOrderStatus"), "None");
        assert.strictEqual(formatter.statusState("", "PurchaseOrderStatus"), "None");
        assert.strictEqual(formatter.statusIcon("reversed", "GoodsReceiptStatus"), "");
        assert.strictEqual(formatter.statusIcon("posted", "GoodsReceiptStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "PurchaseOrderStatus", "partiallyReceived"), "Partially received");
        assert.strictEqual(formatter.enumText(bundle, "PurchaseOrderStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "unrestrictedQuantity", "stock-items"), "Unrestricted stock");
        assert.strictEqual(formatter.fieldLabel(bundle, "quantity", "goods-receipts"), "Quantity");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "PurchaseOrderStatus" }, "partiallyReceived"), "Partially received");
        assert.ok(/ PC$/.test(formatter.display(bundle, { type: "number", name: "receivedQuantity" }, 120, { unit: "PC" })));
        assert.ok(/ KG$/.test(formatter.display(bundle, { type: "number", name: "reorderPoint" }, 2000, { baseUnit: "KG" })));
        assert.ok(/ d$/.test(formatter.display(bundle, { type: "integer", name: "leadTimeDays" }, 10)));
        assert.ok(/8.950/.test(formatter.display(bundle, { type: "number", name: "netValue" }, 8950, { currency: "EUR" })));
    });

    QUnit.test("unit bindings", function (assert) {
        assert.strictEqual(formatter.unitBinding("quantity", "edit>/"), "{edit>/unit}");
        assert.strictEqual(formatter.unitBinding("reorderPoint", "list>"), "{list>baseUnit}");
        assert.strictEqual(formatter.unitBinding("minimumOrderQuantity", "list>"), "{list>orderUnit}");
        assert.strictEqual(formatter.unitBinding("netPrice", "list>"), "{list>currency}");
        assert.strictEqual(formatter.unitBinding("leadTimeDays", "list>"), "d");
        assert.strictEqual(formatter.unitBinding("name", "list>"), "");
    });

    QUnit.test("coverageState, kpiColor, percent and initials", function (assert) {
        assert.strictEqual(formatter.coverageState(100, 100), "Success");
        assert.strictEqual(formatter.coverageState(90, "100"), "Warning");
        assert.strictEqual(formatter.coverageState(50, 100), "Error");
        assert.strictEqual(formatter.kpiColor(96, 95), "Good");
        assert.strictEqual(formatter.kpiColor(70, 85), "Critical");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Purchasing Manager"), "PM");
    });

    QUnit.module("attention");

    QUnit.test("exception items are ordered by severity and open a list", function (assert) {
        const order = { Error: 0, Warning: 1, Information: 2 };
        attention.forEach((a, i) => {
            assert.ok(a.key && a.set && a.icon, a.key + " is complete");
            if (i > 0) {
                assert.ok(order[attention[i - 1].type] <= order[a.type], a.key + " follows severity order");
            }
        });
    });
});
