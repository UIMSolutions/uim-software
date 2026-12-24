/* global QUnit */
sap.ui.define([
    "uim/ps/model/formatter",
    "uim/ps/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.BudgetStatus.approved": "Approved", "field.name": "Name", "field.level": "Level",
            "field.wbs-elements.level": "WBS Level", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("released", "ProjectStatus"), "Success");
        assert.strictEqual(formatter.statusState("locked", "ProjectStatus"), "Warning");
        assert.strictEqual(formatter.statusState("confirmed", "ActivityStatus"), "Information");
        assert.strictEqual(formatter.statusState("exceeded", "BudgetHealth"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "ProjectStatus"), "None");
        assert.strictEqual(formatter.statusState("", "ProjectStatus"), "None");
        assert.strictEqual(formatter.statusIcon("created", "ProjectStatus"), "");
        assert.strictEqual(formatter.statusIcon("released", "ProjectStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "BudgetStatus", "approved"), "Approved");
        assert.strictEqual(formatter.enumText(bundle, "BudgetStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "level", "wbs-elements"), "WBS Level");
        assert.strictEqual(formatter.fieldLabel(bundle, "level", "projects"), "Level");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "BudgetStatus" }, "approved"), "Approved");
        assert.strictEqual(formatter.display(bundle, { type: "number", name: "plannedWork" }, 36), "36 h");
        assert.strictEqual(formatter.display(bundle, { type: "number", name: "progress" }, 36), "36 %");
        assert.ok(/^12.50 EUR$/.test(formatter.display(bundle, { type: "number", name: "actualCost" }, 12.5, { currency: "EUR" })));
    });

    QUnit.test("units", function (assert) {
        assert.strictEqual(formatter.unitBinding("budgetUsage"), "%");
        assert.strictEqual(formatter.unitBinding("actualWork"), "h");
        assert.strictEqual(formatter.unitBinding("name"), "");
        assert.ok(formatter.isAmount("totalBudget") && formatter.isAmount("billingAmount") && !formatter.isAmount("costCategory"));
        assert.strictEqual(formatter.usageState(89.9), "Success");
        assert.strictEqual(formatter.usageState(100), "Warning");
        assert.strictEqual(formatter.usageState(100.1), "Error");
        assert.strictEqual(formatter.barValue(140), 100);
    });

    QUnit.test("notifications, tenants, KPIs and initials", function (assert) {
        assert.strictEqual(formatter.notificationPriority("Error"), "High");
        assert.strictEqual(formatter.notificationPriority("Warning"), "Medium");
        assert.strictEqual(formatter.notificationPriority(""), "None");
        assert.strictEqual(formatter.nameAndKey("ACME Engineering", "acme"), "ACME Engineering (acme)");
        assert.strictEqual(formatter.nameAndKey("default", "default"), "default");
        assert.ok(formatter.relativeTime(new Date().toISOString()).length > 0);
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Max Project Manager"), "MP");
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
