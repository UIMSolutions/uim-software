/* global QUnit */
sap.ui.define([
    "uim/defense/model/formatter"
], function (formatter) {
    "use strict";

    const bundle = {
        texts: { "enum.MissionStatus.inOperation": "In operation", "field.name": "Name", "common.yes": "Yes", "common.no": "No" },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState maps lifecycle values to Fiori value states", function (assert) {
        assert.strictEqual(formatter.statusState("completed"), "Success");
        assert.strictEqual(formatter.statusState("requested"), "Warning");
        assert.strictEqual(formatter.statusState("critical"), "Error");
        assert.strictEqual(formatter.statusState("planned"), "Information");
        assert.strictEqual(formatter.statusState("low", "ReadinessStatus"), "Warning");
        assert.strictEqual(formatter.statusState("low", "Priority"), "None");
        assert.strictEqual(formatter.statusState("urgent", "Priority"), "Error");
        assert.strictEqual(formatter.statusState(""), "None");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "MissionStatus", "inOperation"), "In operation");
        assert.strictEqual(formatter.enumText(bundle, "MissionStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "MissionStatus" }, "inOperation"), "In operation");
    });

    QUnit.test("percentState and initials", function (assert) {
        assert.strictEqual(formatter.percentState(90), "Success");
        assert.strictEqual(formatter.percentState(30), "Error");
        assert.strictEqual(formatter.initials("Mission Planner"), "MP");
    });
});
