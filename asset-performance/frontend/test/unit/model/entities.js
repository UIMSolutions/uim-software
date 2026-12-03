sap.ui.define(["uim/apm/model/entities"], function (entities) {
    "use strict";

    QUnit.module("entities metadata");

    QUnit.test("all list columns and section fields resolve", function (assert) {
        entities.keys.forEach(function (key) {
            var meta = entities.get(key);
            meta.sections.forEach(function (s) {
                s.fields.forEach(function (name) {
                    var f = entities.field(key, name);
                    if (f.type === "enum") {
                        assert.ok(f.values.length > 0, key + "." + name + " has enum values");
                    }
                });
            });
            assert.ok(meta.columns.length > 0, key + " has columns");
        });
    });

    QUnit.test("shared field names resolve per entity", function (assert) {
        assert.strictEqual(entities.field("equipment", "status").enumName, "equipmentStatus");
        assert.strictEqual(entities.field("indicators", "status").readOnly, true);
        assert.strictEqual(entities.field("failure-modes", "category").enumName, "failureCategory");
        assert.strictEqual(entities.url("failure-modes", "a b"), "/api/v1/asset-performance/failure-modes/a%20b");
    });
});
