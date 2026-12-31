sap.ui.define([
    "sap/base/i18n/Localization"
], function (Localization) {
    "use strict";

    // Official languages of the NATO member states, plus Japanese. Same list and order as languages.d in the
    // backend and supportedLocales in manifest.json; backend/tests/i18n_check.py compares them.
    const LIST = [
        { key: "cs", name: "Čeština" },
        { key: "cnr", name: "Crnogorski" },
        { key: "da", name: "Dansk" },
        { key: "de", name: "Deutsch" },
        { key: "et", name: "Eesti" },
        { key: "en", name: "English" },
        { key: "es", name: "Español" },
        { key: "fr", name: "Français" },
        { key: "hr", name: "Hrvatski" },
        { key: "is", name: "Íslenska" },
        { key: "it", name: "Italiano" },
        { key: "lv", name: "Latviešu" },
        { key: "lb", name: "Lëtzebuergesch" },
        { key: "lt", name: "Lietuvių" },
        { key: "hu", name: "Magyar" },
        { key: "nl", name: "Nederlands" },
        { key: "nb", name: "Norsk bokmål" },
        { key: "pl", name: "Polski" },
        { key: "pt", name: "Português" },
        { key: "ro", name: "Română" },
        { key: "sq", name: "Shqip" },
        { key: "sk", name: "Slovenčina" },
        { key: "sl", name: "Slovenščina" },
        { key: "fi", name: "Suomi" },
        { key: "sv", name: "Svenska" },
        { key: "tr", name: "Türkçe" },
        { key: "el", name: "Ελληνικά" },
        { key: "bg", name: "Български" },
        { key: "mk", name: "Македонски" },
        { key: "ja", name: "日本語" }
    ];
    const FALLBACK = "en";

    /** Supported language of a BCP 47 tag: "pt-BR" -> "pt", "nn" and "no" -> "nb", "sr-Latn-ME" -> "cnr". */
    function match(tag) {
        const t = (tag || "").toLowerCase().replace(/_/g, "-");
        if (/^sr\b.*-me$/.test(t)) {
            return "cnr";
        }
        let primary = t.split("-")[0];
        if (primary === "no" || primary === "nn") {
            primary = "nb";
        }
        return LIST.some((l) => l.key === primary) ? primary : FALLBACK;
    }

    return {
        list: LIST,
        match: match,
        /** Language the app is shown in. */
        current: () => match(Localization.getLanguage())
    };
});
