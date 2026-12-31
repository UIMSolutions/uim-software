sap.ui.define([
    "uim/etd/controller/BaseController",
    "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
    "use strict";

    // Topic → icon. Texts live in i18n (help.<topic>.title / help.<topic>.body), the articles exist in English and German;
    // other languages show the English article with a note.
    const TOPICS = [
        ["gettingStarted", "sap-icon://home"],
        ["signIn", "sap-icon://log"],
        ["launchpad", "sap-icon://grid"],
        ["listReport", "sap-icon://list"],
        ["objectPage", "sap-icon://detail-view"],
        ["entity_incidents", "sap-icon://shield"],
        ["entity_alerts", "sap-icon://alert"],
        ["entity_detection-rules", "sap-icon://filter"],
        ["entity_threat-indicators", "sap-icon://warning2"],
        ["entity_security-events", "sap-icon://activity-items"],
        ["entity_log-sources", "sap-icon://it-system"],
        ["correlation", "sap-icon://chain-link"],
        ["incidentResponse", "sap-icon://process"],
        ["closureGate", "sap-icon://approvals"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];


    return BaseController.extend("uim.etd.controller.Help", {
        onInit: function () {
            this.setModel(new JSONModel({ topics: [], current: {}, englishOnly: false }), "help");
            this.getRouter().getRoute("help").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const wanted = event.getParameter("arguments").topic || "gettingStarted";
            const key = TOPICS.some((t) => t[0] === wanted) ? wanted : "gettingStarted";
            const topics = TOPICS.map(([k, icon]) => ({ key: k, icon: icon, title: this.text("help." + k + ".title"), selected: k === key }));
            this.getModel("help").setData({
                topics: topics,
                current: this._topic(key),
                englishOnly: !["en", "de"].includes(window.etdLanguages.current)
            });
        },

        _topic: function (key) {
            return { key: key, title: this.text("help." + key + ".title"), body: this.text("help." + key + ".body") };
        },

        onTopicSelect: function (event) {
            const key = event.getParameter("listItem").getBindingContext("help").getProperty("key");
            this.getRouter().navTo("help", { topic: key }, true);
        }
    });
});
