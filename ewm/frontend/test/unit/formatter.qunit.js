/* global QUnit */
sap.ui.define([
    "uim/ewm/model/formatter"
], function (formatter) {
    "use strict";

    const bundle = {
        texts: {
            "enum.PlanStatus.inReview": "In review", "field.name": "Name", "field.status": "Status",
            "field.sop-cycles.status": "S&OP step", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("approved", "PlanStatus"), "Success");
        assert.strictEqual(formatter.statusState("inReview", "PlanStatus"), "Warning");
        assert.strictEqual(formatter.statusState("open", "ResponseStatus"), "Error");
        assert.strictEqual(formatter.statusState("open", "WorkspaceStatus"), "Warning");
        assert.strictEqual(formatter.statusState("closed", "SopStep"), "Success");
        assert.strictEqual(formatter.statusState("urgent", "Priority"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "PlanStatus"), "None");
        assert.strictEqual(formatter.statusState("", "PlanStatus"), "None");
        assert.strictEqual(formatter.statusIcon("rejected", "ResponseStatus"), "sap-icon://error");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "PlanStatus", "inReview"), "In review");
        assert.strictEqual(formatter.enumText(bundle, "PlanStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "sop-cycles"), "S&OP step");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "demand-plans"), "Status");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "PlanStatus" }, "inReview"), "In review");
        assert.ok(/ EA$/.test(formatter.display(bundle, { type: "number", name: "consensusQuantity" }, 12000, { unit: "EA" })));
        assert.ok(/ %$/.test(formatter.display(bundle, { type: "number", name: "forecastAccuracy" }, 87.5)));
    });

    QUnit.test("unit bindings", function (assert) {
        assert.strictEqual(formatter.unitBinding("plannedQuantity", "edit>/"), "{edit>/unit}");
        assert.strictEqual(formatter.unitBinding("revenueImpact", "list>"), "{list>currency}");
        assert.strictEqual(formatter.unitBinding("serviceLevel", "list>"), "%");
        assert.strictEqual(formatter.unitBinding("name", "list>"), "");
    });

    QUnit.test("coverageState, kpiColor, percent and initials", function (assert) {
        assert.strictEqual(formatter.coverageState(96, 95), "Success");
        assert.strictEqual(formatter.coverageState(85, "95"), "Warning");
        assert.strictEqual(formatter.coverageState(50, 95), "Error");
        assert.strictEqual(formatter.kpiColor(89, 85), "Good");
        assert.strictEqual(formatter.kpiColor(72, 85), "Critical");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Planning Manager"), "PM");
    });
});
