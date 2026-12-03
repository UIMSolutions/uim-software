/* global QUnit */
sap.ui.define([
    "uim/alm/model/formatter"
], function (formatter) {
    "use strict";

    const bundle = {
        texts: {
            "enum.ReleaseStatus.inTest": "In test", "field.name": "Name", "field.status": "Status",
            "field.solutions.status": "Lifecycle stage", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("approved", "ReleaseStatus"), "Success");
        assert.strictEqual(formatter.statusState("inTest", "ReleaseStatus"), "Warning");
        assert.strictEqual(formatter.statusState("failed", "TestCaseStatus"), "Error");
        assert.strictEqual(formatter.statusState("failed", "DeploymentStatus"), "Error");
        assert.strictEqual(formatter.statusState("low", "Severity"), "None");
        assert.strictEqual(formatter.statusState("low", "RiskLevel"), "Success");
        assert.strictEqual(formatter.statusState("new_", "DefectStatus"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "ReleaseStatus"), "None");
        assert.strictEqual(formatter.statusState("", "ReleaseStatus"), "None");
        assert.strictEqual(formatter.statusIcon("down", "EnvironmentStatus"), "sap-icon://error");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "ReleaseStatus", "inTest"), "In test");
        assert.strictEqual(formatter.enumText(bundle, "ReleaseStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "solutions"), "Lifecycle stage");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "releases"), "Status");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "\u2013");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "ReleaseStatus" }, "inTest"), "In test");
    });

    QUnit.test("passRateState, percent and initials", function (assert) {
        assert.strictEqual(formatter.passRateState(96, 95), "Success");
        assert.strictEqual(formatter.passRateState(85, 95), "Warning");
        assert.strictEqual(formatter.passRateState(50, 95), "Error");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Release Manager"), "RM");
    });
});
