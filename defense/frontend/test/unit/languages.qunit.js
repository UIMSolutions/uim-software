/* global QUnit */
sap.ui.define([
    "uim/defense/model/languages"
], function (languages) {
    "use strict";

    QUnit.module("languages");

    QUnit.test("30 unique languages", function (assert) {
        assert.strictEqual(languages.list.length, 30);
        assert.strictEqual(new Set(languages.list.map((l) => l.key)).size, 30);
    });

    QUnit.test("match maps browser tags to supported languages", function (assert) {
        assert.strictEqual(languages.match("pt-BR"), "pt");
        assert.strictEqual(languages.match("nn-NO"), "nb");
        assert.strictEqual(languages.match("no"), "nb");
        assert.strictEqual(languages.match("sr-Latn-ME"), "cnr");
        assert.strictEqual(languages.match("cnr"), "cnr");
        assert.strictEqual(languages.match("sr-RS"), "en");
        assert.strictEqual(languages.match("zh"), "en");
        assert.strictEqual(languages.match(undefined), "en");
    });
});
