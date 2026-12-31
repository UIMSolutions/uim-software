// Runs before UI5 starts: theme and the language chosen earlier on this device.
window["sap-ui-config"] = {
    theme: "sap_fiori_3",
    language: localStorage.getItem("cve.language") || undefined
};
