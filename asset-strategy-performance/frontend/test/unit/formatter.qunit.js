/* global QUnit */
sap.ui.define([
    "uim/asp/model/formatter",
    "uim/asp/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.ReleaseStatus.inReview": "In Review", "field.name": "Name", "field.revision": "Revision",
            "field.instructions.revision": "Instruction Revision", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("critical", "IndicatorStatus"), "Error");
        assert.strictEqual(formatter.statusState("inMaintenance", "EquipmentStatus"), "Warning");
        assert.strictEqual(formatter.statusState("inReview", "ReleaseStatus"), "Information");
        assert.strictEqual(formatter.statusState("completed", "AssessmentStatus"), "Warning");
        assert.strictEqual(formatter.statusState("rejected", "AssessmentStatus"), "Error");
        assert.strictEqual(formatter.statusState("high", "Criticality"), "Error");
        assert.strictEqual(formatter.statusState("identified", "FailureModeStatus"), "Warning");
        assert.strictEqual(formatter.statusState("critical", "Priority"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "ReleaseStatus"), "None");
        assert.strictEqual(formatter.statusState("", "ReleaseStatus"), "None");
        assert.strictEqual(formatter.statusIcon("draft", "ReleaseStatus"), "");
        assert.strictEqual(formatter.statusIcon("released", "ReleaseStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "ReleaseStatus", "inReview"), "In Review");
        assert.strictEqual(formatter.enumText(bundle, "ReleaseStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "revision", "instructions"), "Instruction Revision");
        assert.strictEqual(formatter.fieldLabel(bundle, "revision", "models"), "Revision");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "ReleaseStatus" }, "inReview"), "In Review");
        assert.ok(/36/.test(formatter.display(bundle, { type: "number", name: "currentValue" }, 36)));
    });

    QUnit.test("units", function (assert) {
        assert.strictEqual(formatter.unitBinding("availability"), "%");
        assert.strictEqual(formatter.unitBinding("name"), "");
    });

    QUnit.test("notifications, tenants, KPIs and initials", function (assert) {
        assert.strictEqual(formatter.notificationPriority("Error"), "High");
        assert.strictEqual(formatter.notificationPriority("Warning"), "Medium");
        assert.strictEqual(formatter.notificationPriority(""), "None");
        assert.strictEqual(formatter.nameAndKey("ACME Utilities", "acme"), "ACME Utilities (acme)");
        assert.strictEqual(formatter.nameAndKey("default", "default"), "default");
        assert.ok(formatter.relativeTime(new Date().toISOString()).length > 0);
        assert.strictEqual(formatter.coverageState(100, 100), "Success");
        assert.strictEqual(formatter.coverageState(90, "100"), "Warning");
        assert.strictEqual(formatter.kpiColor(96, 95), "Good");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Maria Asset Manager"), "MA");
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
