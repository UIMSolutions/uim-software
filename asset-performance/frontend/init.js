/* Applies the user's saved language and theme before the UI5 core boots. */
(function () {
    "use strict";
    var store = window.localStorage;
    var language = store.getItem("uim.apm.language");
    if (!language) {
        language = (navigator.language || "en").toLowerCase().indexOf("de") === 0 ? "de" : "en";
    }
    window["sap-ui-config"] = {
        theme: store.getItem("uim.apm.theme") || "sap_horizon",
        language: language,
        supportedLocales: ["en", "de"],
        fallbackLocale: "en",
        // Sources are served unbuilt; a UI5 Tooling build (ui5 build) creates Component-preload.js.
        "xx-componentPreload": window.location.search.indexOf("preload=true") >= 0 ? "async" : "off"
    };
    document.documentElement.lang = language;
}());
