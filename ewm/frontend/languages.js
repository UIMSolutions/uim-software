/* Languages of the user interface: official languages of all NATO member states, plus Japanese.
 * Loaded as a plain script before UI5 (index.html); model/languages.js offers it to the modules.
 * Keep in sync with backend/source/uim/platform/ewm/domain/types/languages.d and manifest.json
 * (checked by backend/tests/check_i18n.py). */
(function () {
    "use strict";

    const LIST = [
        { key: "en", name: "English" },
        { key: "bg", name: "Български" },
        { key: "cnr", name: "Crnogorski" },
        { key: "cs", name: "Čeština" },
        { key: "da", name: "Dansk" },
        { key: "de", name: "Deutsch" },
        { key: "el", name: "Ελληνικά" },
        { key: "es", name: "Español" },
        { key: "et", name: "Eesti" },
        { key: "fi", name: "Suomi" },
        { key: "fr", name: "Français" },
        { key: "hr", name: "Hrvatski" },
        { key: "hu", name: "Magyar" },
        { key: "is", name: "Íslenska" },
        { key: "it", name: "Italiano" },
        { key: "ja", name: "日本語" },
        { key: "lb", name: "Lëtzebuergesch" },
        { key: "lt", name: "Lietuvių" },
        { key: "lv", name: "Latviešu" },
        { key: "mk", name: "Македонски" },
        { key: "nl", name: "Nederlands" },
        { key: "no", name: "Norsk" },
        { key: "pl", name: "Polski" },
        { key: "pt", name: "Português" },
        { key: "ro", name: "Română" },
        { key: "sk", name: "Slovenčina" },
        { key: "sl", name: "Slovenščina" },
        { key: "sq", name: "Shqip" },
        { key: "sv", name: "Svenska" },
        { key: "tr", name: "Türkçe" }
    ];

    /** Supported language of a BCP 47 tag ("de-AT" → "de", "nb-NO" → "no", "sr-Latn-ME" → "cnr"), "" if there is none. */
    function resolve(tag) {
        const t = String(tag || "").trim().toLowerCase().replace(/_/g, "-");
        if (t === "sr-me" || t === "sr-latn-me") return "cnr";
        const primary = t.split("-")[0];
        const key = primary === "nb" || primary === "nn" ? "no" : primary;
        return LIST.some((l) => l.key === key) ? key : "";
    }

    /** First supported language of a preference list, English if nothing matches. */
    function negotiate(tags) {
        for (const tag of tags || []) {
            const key = resolve(tag);
            if (key) return key;
        }
        return "en";
    }

    window.EWM_LANGUAGES = { list: LIST, resolve: resolve, negotiate: negotiate };
}());
