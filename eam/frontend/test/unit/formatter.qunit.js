/* global QUnit */
sap.ui.define([
    "uim/eam/model/formatter",
    "uim/eam/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.OrderStatus.inProgress": "In progress", "field.name": "Name", "field.status": "Status",
            "field.maintenance-orders.plannedHours": "Planned effort", "field.quantity": "Quantity", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("closed", "OrderStatus"), "Success");
        assert.strictEqual(formatter.statusState("created", "OrderStatus"), "Warning");
        assert.strictEqual(formatter.statusState("inMaintenance", "EquipmentStatus"), "Warning");
        assert.strictEqual(formatter.statusState("outstanding", "NotificationStatus"), "Warning");
        assert.strictEqual(formatter.statusState("suspended", "TenantStatus"), "Warning");
        assert.strictEqual(formatter.statusState("high", "Criticality"), "Error");
        assert.strictEqual(formatter.statusState("veryHigh", "Priority"), "Error");
        assert.strictEqual(formatter.statusState("emergency", "OrderType"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "OrderStatus"), "None");
        assert.strictEqual(formatter.statusState("", "OrderStatus"), "None");
        assert.strictEqual(formatter.statusIcon("cancelled", "OrderStatus"), "");
        assert.strictEqual(formatter.statusIcon("completed", "OrderStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "OrderStatus", "inProgress"), "In progress");
        assert.strictEqual(formatter.enumText(bundle, "OrderStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "plannedHours", "maintenance-orders"), "Planned effort");
        assert.strictEqual(formatter.fieldLabel(bundle, "quantity", "material-boms"), "Quantity");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "OrderStatus" }, "inProgress"), "In progress");
        assert.ok(/ SET$/.test(formatter.display(bundle, { type: "number", name: "quantity" }, 2, { unit: "SET" })));
        assert.ok(/ h$/.test(formatter.display(bundle, { type: "number", name: "plannedHours" }, 4.5)));
        assert.ok(/ d$/.test(formatter.display(bundle, { type: "integer", name: "leadTimeDays" }, 14)));
        assert.ok(/1.200/.test(formatter.display(bundle, { type: "number", name: "estimatedCost" }, 1200, { currency: "EUR" })));
    });

    QUnit.test("unit bindings", function (assert) {
        assert.strictEqual(formatter.unitBinding("quantity", "edit>/"), "{edit>/unit}");
        assert.strictEqual(formatter.unitBinding("actualCost", "list>"), "{list>currency}");
        assert.strictEqual(formatter.unitBinding("plannedHours", "list>"), "h");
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
        assert.strictEqual(formatter.initials("Maintenance Planner"), "MP");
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
