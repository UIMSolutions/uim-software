sap.ui.define([
    "sap/base/i18n/Localization", "sap/base/i18n/ResourceBundle"
], function (Localization, ResourceBundle) {
    "use strict";

    // Languages in their own name: English, the national languages of all NATO members, Japanese.
    const languages = {
        bg: "Български", cnr: "Crnogorski", cs: "Čeština", da: "Dansk", de: "Deutsch", el: "Ελληνικά",
        en: "English", es: "Español", et: "Eesti", fi: "Suomi", fr: "Français", hr: "Hrvatski", hu: "Magyar",
        is: "Íslenska", it: "Italiano", ja: "日本語", lb: "Lëtzebuergesch", lt: "Lietuvių", lv: "Latviešu",
        mk: "Македонски", nl: "Nederlands", no: "Norsk", pl: "Polski", pt: "Português", ro: "Română",
        sk: "Slovenčina", sl: "Slovenščina", sq: "Shqip", sv: "Svenska", tr: "Türkçe"
    };
    let bundle;

    /**
     * Loads the bundle of exactly this language. The i18n model updates itself in the background and may
     * still return its previous bundle right after a change.
     */
    async function load(language) {
        bundle = await ResourceBundle.create({
            url: sap.ui.require.toUrl("uim/cve/i18n/i18n.properties"),
            locale: language,
            supportedLocales: Object.keys(languages),
            fallbackLocale: "en",
            async: true
        });
        document.title = bundle.getText("appTitle");
    }

    return {
        languages: Object.keys(languages).map((key) => ({ key: key, text: languages[key] }))
            .sort((a, b) => a.text.localeCompare(b.text)),

        init: function () {
            return load(this.current());
        },

        /** Switches the language of the whole app without a reload and remembers it on this device. */
        setLanguage: async function (language) {
            if (!languages[language]) {
                return;
            }
            localStorage.setItem("cve.language", language);
            Localization.setLanguage(language);
            await load(language);
        },

        /** Key of the current language in the list above. */
        current: function () {
            const language = Localization.getLanguage().split("-")[0].toLowerCase();
            const key = language === "nb" || language === "nn" ? "no" : language;
            return languages[key] ? key : "en";
        },

        get: (key, args) => bundle.getText(key, args),

        /** Text of an enumeration value, e.g. severity_high. */
        code: (kind, value) => value ? bundle.getText(kind + "_" + value) : ""
    };
});
