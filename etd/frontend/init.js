/*
 * Runs before UI5: applies the user preferences (language, theme). A separate file instead of an inline script,
 * so that the Content-Security-Policy can forbid inline scripts.
 *
 * window.etdLanguages lists every national official language of the NATO member states, plus Japanese.
 * Keep it in sync with the backend (domain/types/languages.d) and the supportedLocales of manifest.json.
 */
(function () {
    "use strict";

    const STORAGE_KEY = "etd.language";
    // ui5: language tag for UI5 if it differs from the key ("pt" alone means Brazilian Portuguese there).
    // format: locale for dates and numbers of languages without UI5 locale data.
    const LIST = [
        { key: "en", name: "English" },
        { key: "bg", name: "Български" },
        { key: "cs", name: "Čeština" },
        { key: "cnr", name: "Crnogorski" },
        { key: "da", name: "Dansk" },
        { key: "de", name: "Deutsch" },
        { key: "et", name: "Eesti" },
        { key: "el", name: "Ελληνικά" },
        { key: "es", name: "Español" },
        { key: "fr", name: "Français" },
        { key: "hr", name: "Hrvatski" },
        { key: "is", name: "Íslenska", format: "en-GB" },
        { key: "it", name: "Italiano" },
        { key: "lv", name: "Latviešu" },
        { key: "lb", name: "Lëtzebuergesch", format: "de" },
        { key: "lt", name: "Lietuvių" },
        { key: "hu", name: "Magyar" },
        { key: "mk", name: "Македонски" },
        { key: "nl", name: "Nederlands" },
        { key: "nb", name: "Norsk bokmål" },
        { key: "pl", name: "Polski" },
        { key: "pt", name: "Português", ui5: "pt-PT" },
        { key: "ro", name: "Română" },
        { key: "sq", name: "Shqip", format: "en-GB" },
        { key: "sk", name: "Slovenčina" },
        { key: "sl", name: "Slovenščina" },
        { key: "fi", name: "Suomi" },
        { key: "sv", name: "Svenska" },
        { key: "tr", name: "Türkçe" },
        { key: "ja", name: "日本語" }
    ];

    /** Maps a BCP 47 tag to a supported language key; "" if there is none (same rules as the backend). */
    function normalize(tag) {
        const parts = String(tag || "").toLowerCase().replace(/_/g, "-").split("-");
        if (parts[0] === "no" || parts[0] === "nn") return "nb";
        if (parts[0] === "sh" || (parts[0] === "sr" && parts.includes("me"))) return "cnr";
        return LIST.some((l) => l.key === parts[0]) ? parts[0] : "";
    }

    const chosen = normalize(localStorage.getItem(STORAGE_KEY));
    const current = chosen || (navigator.languages || [navigator.language]).map(normalize).find(Boolean) || "en";
    const entry = LIST.find((l) => l.key === current);

    window.etdLanguages = {
        list: LIST,
        current: current,
        isChosen: () => !!normalize(localStorage.getItem(STORAGE_KEY)),
        normalize: normalize,
        /** Stores the language of this browser; it takes effect with the next page load. */
        choose: (key) => localStorage.setItem(STORAGE_KEY, normalize(key) || "en")
    };

    document.documentElement.lang = current;
    window["sap-ui-config"] = {
        language: entry.ui5 || entry.key,
        theme: localStorage.getItem("etd.theme") || "sap_fiori_3"
    };
    if (entry.format) {
        window["sap-ui-config"].formatLocale = entry.format;
    }
}());
