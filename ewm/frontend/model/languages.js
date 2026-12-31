sap.ui.define([
    "sap/base/i18n/Localization",
    "sap/base/i18n/Formatting"
], function (Localization, Formatting) {
    "use strict";

    const STORAGE_KEY = "ewm.language";
    const languages = window.EWM_LANGUAGES;

    // OpenUI5 has no locale data for these languages and would format dates and numbers the English way.
    const FORMATS = {
        is: { date: "d.M.yyyy" },
        lb: { date: "dd.MM.yyyy" },
        sq: { date: "d.M.yyyy" }
    };

    const current = () => languages.resolve(Localization.getLanguage()) || "en";

    const format = FORMATS[current()];
    if (format) {
        Formatting.setDatePattern("short", format.date);
        Formatting.setDatePattern("medium", format.date);
        Formatting.setTimePattern("short", "HH:mm");
        Formatting.setTimePattern("medium", "HH:mm:ss");
        Formatting.setNumberSymbol("decimal", ",");
        Formatting.setNumberSymbol("group", current() === "sq" ? "\u00a0" : ".");
    }

    return {
        /** Supported languages: [{ key, name }]. */
        list: languages.list,
        resolve: languages.resolve,
        negotiate: languages.negotiate,
        /** Language code the app runs in. */
        current: current,
        /** Language the user picked in this browser, "" if none. */
        chosen: () => languages.resolve(localStorage.getItem(STORAGE_KEY)),
        /** Stores the choice; it takes effect with the next page load. */
        choose: (key) => localStorage.setItem(STORAGE_KEY, key)
    };
});
