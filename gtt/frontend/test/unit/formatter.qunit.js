/* global QUnit */
sap.ui.define([
    "uim/gtt/model/formatter",
    "uim/gtt/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.ShipmentStatus.inTransit": "In Transit", "field.name": "Name", "field.orderNumber": "Order Number",
            "field.purchase-orders.orderNumber": "Purchase Order", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("exception", "ShipmentStatus"), "Error");
        assert.strictEqual(formatter.statusState("delayed", "ShipmentStatus"), "Warning");
        assert.strictEqual(formatter.statusState("confirmed", "PurchaseOrderStatus"), "Information");
        assert.strictEqual(formatter.statusState("confirmed", "DeliveryStatus"), "Success");
        assert.strictEqual(formatter.statusState("error", "EventStatus"), "Error");
        assert.strictEqual(formatter.statusState("deprecated", "ModelStatus"), "None");
        assert.strictEqual(formatter.statusState("unknown", "ShipmentStatus"), "None");
        assert.strictEqual(formatter.statusState("", "ShipmentStatus"), "None");
        assert.strictEqual(formatter.statusIcon("created", "ShipmentStatus"), "");
        assert.strictEqual(formatter.statusIcon("active", "ModelStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "ShipmentStatus", "inTransit"), "In Transit");
        assert.strictEqual(formatter.enumText(bundle, "ShipmentStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "orderNumber", "purchase-orders"), "Purchase Order");
        assert.strictEqual(formatter.fieldLabel(bundle, "orderNumber", "sales-orders"), "Order Number");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "ShipmentStatus" }, "inTransit"), "In Transit");
        assert.ok(/ %$/.test(formatter.display(bundle, { type: "integer", name: "completionPercent" }, 80)));
    });

    QUnit.test("units", function (assert) {
        assert.strictEqual(formatter.unitBinding("completionPercent"), "%");
        assert.strictEqual(formatter.unitBinding("name"), "");
    });

    QUnit.test("notifications, tenants, KPIs and initials", function (assert) {
        assert.strictEqual(formatter.notificationPriority("Error"), "High");
        assert.strictEqual(formatter.notificationPriority("Warning"), "Medium");
        assert.strictEqual(formatter.notificationPriority(""), "None");
        assert.strictEqual(formatter.nameAndKey("ACME Logistics", "acme"), "ACME Logistics (acme)");
        assert.strictEqual(formatter.nameAndKey("default", "default"), "default");
        assert.ok(formatter.relativeTime(new Date().toISOString()).length > 0);
        assert.strictEqual(formatter.coverageState(100, 100), "Success");
        assert.strictEqual(formatter.coverageState(90, "100"), "Warning");
        assert.strictEqual(formatter.kpiColor(96, 95), "Good");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Max Control Tower Manager"), "MC");
    });

    QUnit.module("attention");

    QUnit.test("items are ordered by severity and open a list", function (assert) {
        const order = { Error: 0, Warning: 1, Information: 2 };
        attention.forEach((a, i) => {
            assert.ok(a.key && a.set && a.icon, a.key + " is complete");
            if (i > 0) {
                assert.ok(order[attention[i - 1].type] <= order[a.type], a.key + " follows severity order");
            }
        });
    });
});
