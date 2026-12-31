/* Applies the user preferences (language, theme) before UI5 starts. A file of its own, because the content
 * security policy of the service does not allow inline scripts. */
(function () {
    "use strict";
    const languages = window.EWM_LANGUAGES;
    window["sap-ui-config"] = {
        language: languages.resolve(localStorage.getItem("ewm.language")) || languages.negotiate(navigator.languages),
        theme: localStorage.getItem("ewm.theme") || "sap_fiori_3"
    };
}());
