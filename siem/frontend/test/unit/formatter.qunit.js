/* global QUnit */
sap.ui.define([
    "uim/siem/model/formatter",
    "uim/siem/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.AlertStatus.falsePositive": "False Positive", "enum.Severity.critical": "Critical", "field.name": "Name", "field.status": "Status",
            "field.correlation-rules.severity": "Alert Severity", "field.severity": "Severity", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("critical", "Severity"), "Error");
        assert.strictEqual(formatter.statusState("medium", "Severity"), "Warning");
        assert.strictEqual(formatter.statusState("informational", "Severity"), "None");
        assert.strictEqual(formatter.statusState("open", "AlertStatus"), "Error");
        assert.strictEqual(formatter.statusState("resolved", "AlertStatus"), "Success");
        assert.strictEqual(formatter.statusState("open", "IncidentStatus"), "Error");
        assert.strictEqual(formatter.statusState("contained", "IncidentStatus"), "Information");
        assert.strictEqual(formatter.statusState("enabled", "RuleStatus"), "Success");
        assert.strictEqual(formatter.statusState("testing", "RuleStatus"), "Warning");
        assert.strictEqual(formatter.statusState("red", "TlpLevel"), "Error");
        assert.strictEqual(formatter.statusState("unknown", "AlertStatus"), "None");
        assert.strictEqual(formatter.statusState("", "AlertStatus"), "None");
        assert.strictEqual(formatter.statusIcon("archived", "EventStatus"), "");
        assert.strictEqual(formatter.statusIcon("active", "AssetStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "AlertStatus", "falsePositive"), "False Positive");
        assert.strictEqual(formatter.enumText(bundle, "AlertStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "severity", "correlation-rules"), "Alert Severity");
        assert.strictEqual(formatter.fieldLabel(bundle, "severity", "alerts"), "Severity");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "Severity" }, "critical"), "Critical");
        assert.ok(/ %$/.test(formatter.display(bundle, { type: "integer", name: "riskScore" }, 80)));
        assert.ok(/10 min$/.test(formatter.display(bundle, { type: "integer", name: "windowSeconds" }, 600)));
    });

    QUnit.test("units, durations and risk", function (assert) {
        assert.strictEqual(formatter.unitBinding("riskScore"), "%");
        assert.strictEqual(formatter.unitBinding("windowSeconds"), "s");
        assert.strictEqual(formatter.unitBinding("name"), "");
        assert.ok(/1 h$/.test(formatter.duration(3600)));
        assert.ok(/2 d$/.test(formatter.duration(172800)));
        assert.ok(/45 s$/.test(formatter.duration(45)));
        assert.strictEqual(formatter.riskState(90), "Error");
        assert.strictEqual(formatter.riskState(60), "Warning");
        assert.strictEqual(formatter.riskState(10), "Information");
        assert.strictEqual(formatter.riskState(0), "None");
    });

    QUnit.test("notifications, tenants, KPIs and initials", function (assert) {
        assert.strictEqual(formatter.notificationPriority("Error"), "High");
        assert.strictEqual(formatter.notificationPriority("Warning"), "Medium");
        assert.strictEqual(formatter.notificationPriority(""), "None");
        assert.strictEqual(formatter.nameAndKey("ACME Corp SOC", "acme"), "ACME Corp SOC (acme)");
        assert.strictEqual(formatter.nameAndKey("default", "default"), "default");
        assert.ok(formatter.relativeTime(new Date().toISOString()).length > 0);
        assert.strictEqual(formatter.coverageState(100, 100), "Success");
        assert.strictEqual(formatter.coverageState(90, "100"), "Warning");
        assert.strictEqual(formatter.kpiColor(96, 95), "Good");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Mia SOC Manager"), "MS");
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
