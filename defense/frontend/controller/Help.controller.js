sap.ui.define([
    "uim/defense/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "uim/defense/model/languages"
], function (BaseController, JSONModel, languages) {
    "use strict";

    // Languages with translated help articles.
    const TRANSLATED = ["en", "de"];

    // Topic → icon. Texts live in i18n (help.<topic>.title / help.<topic>.body), articles without a translation are shown in English.
    const TOPICS = [
        ["gettingStarted", "sap-icon://home"],
        ["signIn", "sap-icon://log"],
        ["launchpad", "sap-icon://grid"],
        ["listReport", "sap-icon://list"],
        ["objectPage", "sap-icon://detail-view"],
        ["entity_missions", "sap-icon://flag"],
        ["entity_exercises", "sap-icon://physical-activity"],
        ["entity_contingents", "sap-icon://group"],
        ["entity_readiness", "sap-icon://status-positive"],
        ["entity_redeployment-orders", "sap-icon://shipping-status"],
        ["entity_maintenance-tasks", "sap-icon://wrench"],
        ["entity_budget-triggers", "sap-icon://money-bills"],
        ["entity_offline-sync-records", "sap-icon://synchronize"],
        ["approvals", "sap-icon://approvals"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];

    return BaseController.extend("uim.defense.controller.Help", {
        onInit: function () {
            this.setModel(new JSONModel({ topics: [], current: {} }), "help");
            this.getRouter().getRoute("help").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const wanted = event.getParameter("arguments").topic || "gettingStarted";
            const key = TOPICS.some((t) => t[0] === wanted) ? wanted : "gettingStarted";
            const topics = TOPICS.map(([k, icon]) => ({ key: k, icon: icon, title: this.text("help." + k + ".title"), selected: k === key }));
            this.getModel("help").setData({ topics: topics, current: this._topic(key) });
        },

        _topic: function (key) {
            return { key: key, englishOnly: TRANSLATED.indexOf(languages.current()) < 0, title: this.text("help." + key + ".title"), body: this.text("help." + key + ".body") };
        },

        onTopicSelect: function (event) {
            const key = event.getParameter("listItem").getBindingContext("help").getProperty("key");
            this.getRouter().navTo("help", { topic: key }, true);
        }
    });
});
