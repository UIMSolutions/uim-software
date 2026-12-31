sap.ui.define([
    "sap/base/i18n/Localization",
    "sap/ui/model/json/JSONModel"
], function (Localization, JSONModel) {
    "use strict";

    // Languages of the texts in i18n/, named in the language itself. Keep in sync with manifest.json and with
    // supportedLanguages in the backend (domain/types/languages.d).
    const ITEMS = [
        { key: "en", name: "English" },
        { key: "fr", name: "Fran\u00e7ais" },
        { key: "de", name: "Deutsch" },
        { key: "ja", name: "\u65e5\u672c\u8a9e" }
    ];
    const FALLBACK = "en";

    return {
        keys: () => ITEMS.map((l) => l.key),

        /** Supported language of a locale ("fr-BE" → "fr"); English for all others. */
        match: function (locale) {
            const key = (locale || "").slice(0, 2).toLowerCase();
            return ITEMS.some((l) => l.key === key) ? key : FALLBACK;
        },

        /** Language the application is shown in. */
        current: function () {
            return this.match(Localization.getLanguage());
        },

        createModel: function () {
            const model = new JSONModel({ items: ITEMS.map((l) => ({ key: l.key, name: l.name, code: l.key.toUpperCase() })) });
            model.setDefaultBindingMode("OneWay");
            return model;
        }
    };
});
