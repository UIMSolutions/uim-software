/* global QUnit */
sap.ui.define([
    "uim/ewm/model/languages",
    "sap/base/util/LoaderExtensions"
], function (languages, LoaderExtensions) {
    "use strict";

    QUnit.module("languages");

    QUnit.test("language tags resolve to supported languages", function (assert) {
        assert.strictEqual(languages.resolve("de-AT"), "de");
        assert.strictEqual(languages.resolve("nb-NO"), "no");
        assert.strictEqual(languages.resolve("nn"), "no");
        assert.strictEqual(languages.resolve("sr-Latn-ME"), "cnr");
        assert.strictEqual(languages.resolve("cnr"), "cnr");
        assert.strictEqual(languages.resolve("ja_JP"), "ja");
        assert.strictEqual(languages.resolve("zh"), "");
        assert.strictEqual(languages.resolve(null), "");
        assert.strictEqual(languages.negotiate(["zh-CN", "tr-TR", "en"]), "tr");
        assert.strictEqual(languages.negotiate(["zh"]), "en");
        assert.strictEqual(languages.negotiate(undefined), "en");
    });

    QUnit.test("the manifest declares the same languages", function (assert) {
        const manifest = LoaderExtensions.loadResource("uim/ewm/manifest.json");
        const keys = languages.list.map((l) => l.key);
        assert.strictEqual(keys.length, 30);
        assert.deepEqual(manifest["sap.app"].i18n.supportedLocales, keys);
        assert.deepEqual(manifest["sap.ui5"].models.i18n.settings.supportedLocales, keys);
    });
});
