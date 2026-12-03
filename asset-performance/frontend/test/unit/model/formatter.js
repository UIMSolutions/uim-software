sap.ui.define([
    "uim/apm/model/formatter",
    "sap/ui/core/library"
], function (formatter, coreLibrary) {
    "use strict";

    var ValueState = coreLibrary.ValueState;

    QUnit.module("formatter");

    QUnit.test("state maps status values to semantic colors", function (assert) {
        assert.strictEqual(formatter.state("critical"), ValueState.Error);
        assert.strictEqual(formatter.state("warning"), ValueState.Warning);
        assert.strictEqual(formatter.state("normal"), ValueState.Success);
        assert.strictEqual(formatter.state("draft"), ValueState.Information);
        assert.strictEqual(formatter.state("whatever"), ValueState.None);
    });

    QUnit.test("rpnState follows the backend risk classes", function (assert) {
        assert.strictEqual(formatter.rpnState(250), ValueState.Error);
        assert.strictEqual(formatter.rpnState(100), ValueState.Warning);
        assert.strictEqual(formatter.rpnState(45), ValueState.Success);
        assert.strictEqual(formatter.rpnState(0), ValueState.None);
    });

    QUnit.test("initials", function (assert) {
        assert.strictEqual(formatter.initials("Jane Doe"), "JD");
        assert.strictEqual(formatter.initials("demo.viewer"), "DV");
        assert.strictEqual(formatter.initials(""), "");
    });

    QUnit.test("isOverdue", function (assert) {
        assert.ok(formatter.isOverdue("2000-01-01"));
        assert.notOk(formatter.isOverdue("2999-01-01"));
        assert.notOk(formatter.isOverdue(""));
    });

    QUnit.test("enumText falls back to the raw value", function (assert) {
        var bundle = { hasText: function (k) { return k === "enum.criticality.high"; }, getText: function () { return "High"; } };
        assert.strictEqual(formatter.enumText(bundle, "criticality", "high"), "High");
        assert.strictEqual(formatter.enumText(bundle, "criticality", "odd"), "odd");
        assert.strictEqual(formatter.enumText(bundle, "criticality", ""), "");
    });
});
