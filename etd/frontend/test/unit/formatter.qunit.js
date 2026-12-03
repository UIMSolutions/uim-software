/* global QUnit */
sap.ui.define([
    "uim/etd/model/formatter"
], function (formatter) {
    "use strict";

    const bundle = {
        texts: {
            "enum.IncidentStatus.investigating": "Investigating", "field.name": "Name", "field.status": "Status",
            "field.log-sources.status": "Connection status", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("closed", "IncidentStatus"), "Success");
        assert.strictEqual(formatter.statusState("investigating", "IncidentStatus"), "Warning");
        assert.strictEqual(formatter.statusState("open", "AlertStatus"), "Error");
        assert.strictEqual(formatter.statusState("active", "RuleStatus"), "Success");
        assert.strictEqual(formatter.statusState("active", "IndicatorStatus"), "Error");
        assert.strictEqual(formatter.statusState("low", "Severity"), "None");
        assert.strictEqual(formatter.statusState("critical", "Severity"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "IncidentStatus"), "None");
        assert.strictEqual(formatter.statusState("", "IncidentStatus"), "None");
        assert.strictEqual(formatter.statusIcon("error", "LogSourceStatus"), "sap-icon://error");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "IncidentStatus", "investigating"), "Investigating");
        assert.strictEqual(formatter.enumText(bundle, "IncidentStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "log-sources"), "Connection status");
        assert.strictEqual(formatter.fieldLabel(bundle, "status", "incidents"), "Status");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "IncidentStatus" }, "investigating"), "Investigating");
    });

    QUnit.test("percent and initials", function (assert) {
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("SOC Analyst"), "SA");
    });
});
