/* global QUnit */
sap.ui.define([
    "uim/bw/model/formatter",
    "uim/bw/model/attention"
], function (formatter, attention) {
    "use strict";

    const bundle = {
        texts: {
            "enum.ObjectStatus.revised": "Revised", "enum.RunStatus.failed": "Failed", "field.name": "Name", "field.status": "Status",
            "field.queries.providerId": "CompositeProvider", "field.providerId": "Provider", "common.yes": "Yes", "common.no": "No"
        },
        hasText: function (k) { return k in this.texts; },
        getText: function (k) { return this.texts[k]; }
    };

    QUnit.module("formatter");

    QUnit.test("statusState interprets values per enumeration", function (assert) {
        assert.strictEqual(formatter.statusState("draft", "ObjectStatus"), "Information");
        assert.strictEqual(formatter.statusState("active", "ObjectStatus"), "Success");
        assert.strictEqual(formatter.statusState("revised", "ObjectStatus"), "Warning");
        assert.strictEqual(formatter.statusState("obsolete", "ObjectStatus"), "None");
        assert.strictEqual(formatter.statusState("failed", "RunStatus"), "Error");
        assert.strictEqual(formatter.statusState("succeeded", "RunStatus"), "Success");
        assert.strictEqual(formatter.statusState("warning", "RunStatus"), "Warning");
        assert.strictEqual(formatter.statusState("unknown", "RunStatus"), "None");
        assert.strictEqual(formatter.statusState("", "ObjectStatus"), "None");
        assert.strictEqual(formatter.statusIcon("obsolete", "ObjectStatus"), "");
        assert.strictEqual(formatter.statusIcon("active", "ObjectStatus"), "sap-icon://sys-enter-2");
    });

    QUnit.test("enumText and fieldLabel use i18n with fallback", function (assert) {
        assert.strictEqual(formatter.enumText(bundle, "ObjectStatus", "revised"), "Revised");
        assert.strictEqual(formatter.enumText(bundle, "RunStatus", "unknown"), "unknown");
        assert.strictEqual(formatter.fieldLabel(bundle, "name"), "Name");
        assert.strictEqual(formatter.fieldLabel(bundle, "providerId", "queries"), "CompositeProvider");
        assert.strictEqual(formatter.fieldLabel(bundle, "providerId", "open-hub-destinations"), "Provider");
        assert.strictEqual(formatter.fieldLabel(bundle, "other"), "other");
    });

    QUnit.test("display formats typed values with units", function (assert) {
        assert.strictEqual(formatter.display(bundle, { type: "boolean" }, true), "Yes");
        assert.strictEqual(formatter.display(bundle, { type: "string" }, ""), "–");
        assert.ok(formatter.display(bundle, { type: "date" }, "2026-12-03").length > 0);
        assert.ok(formatter.display(bundle, { type: "datetime" }, "2026-12-03T06:00:00Z").length > 0);
        assert.strictEqual(formatter.display(bundle, { type: "enum", enum: "RunStatus" }, "failed"), "Failed");
        assert.ok(/ ms$/.test(formatter.display(bundle, { type: "integer", name: "durationMs" }, 850)));
    });

    QUnit.test("units, durations and record counts", function (assert) {
        assert.strictEqual(formatter.unitBinding("durationMs"), "ms");
        assert.strictEqual(formatter.unitBinding("name"), "");
        assert.ok(/1 h$/.test(formatter.duration(3600)));
        assert.ok(/2 d$/.test(formatter.duration(172800)));
        assert.ok(/45 s$/.test(formatter.duration(45)));
        assert.ok(/ ms$/.test(formatter.milliseconds(850)));
        assert.ok(/ s$/.test(formatter.milliseconds(12400)));
        assert.ok(/ min$/.test(formatter.milliseconds(192000)));
        assert.ok(formatter.integer(1234567).replace(/\D/g, "") === "1234567");
        assert.strictEqual(formatter.integer(""), "");
    });

    QUnit.test("notifications, tenants, KPIs and initials", function (assert) {
        assert.strictEqual(formatter.notificationPriority("Error"), "High");
        assert.strictEqual(formatter.notificationPriority("Warning"), "Medium");
        assert.strictEqual(formatter.notificationPriority(""), "None");
        assert.strictEqual(formatter.nameAndKey("ACME Corp Analytics", "acme"), "ACME Corp Analytics (acme)");
        assert.strictEqual(formatter.nameAndKey("default", "default"), "default");
        assert.ok(formatter.relativeTime(new Date().toISOString()).length > 0);
        assert.strictEqual(formatter.coverageState(100, 100), "Success");
        assert.strictEqual(formatter.coverageState(90, "100"), "Warning");
        assert.strictEqual(formatter.kpiColor(96, 95), "Good");
        assert.ok(formatter.percent(87.4).indexOf("87") === 0);
        assert.strictEqual(formatter.initials("Mia Modeler"), "MM");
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
