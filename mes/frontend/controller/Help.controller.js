sap.ui.define([
    "uim/mes/controller/BaseController",
    "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
    "use strict";

    // Topic → icon. Texts live in i18n (help.<topic>.title / help.<topic>.body), so help is bilingual.
    const TOPICS = [
        ["gettingStarted", "sap-icon://home"],
        ["signIn", "sap-icon://log"],
        ["launchpad", "sap-icon://grid"],
        ["listReport", "sap-icon://list"],
        ["objectPage", "sap-icon://detail-view"],
        ["entity_work-centers", "sap-icon://factory"],
        ["entity_materials", "sap-icon://product"],
        ["entity_production-orders", "sap-icon://documents"],
        ["entity_operations", "sap-icon://process"],
        ["entity_production-confirmations", "sap-icon://accept"],
        ["entity_downtime-events", "sap-icon://lateness"],
        ["entity_quality-inspections", "sap-icon://inspection"],
        ["entity_nonconformances", "sap-icon://quality-issue"],
        ["entity_batches", "sap-icon://tag"],
        ["entity_material-consumptions", "sap-icon://move"],
        ["lifecycle", "sap-icon://process"],
        ["completionGate", "sap-icon://complete"],
        ["genealogy", "sap-icon://tree"],
        ["oee", "sap-icon://performance"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];

    return BaseController.extend("uim.mes.controller.Help", {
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
            return { key: key, title: this.text("help." + key + ".title"), body: this.text("help." + key + ".body") };
        },

        onTopicSelect: function (event) {
            const key = event.getParameter("listItem").getBindingContext("help").getProperty("key");
            this.getRouter().navTo("help", { topic: key }, true);
        }
    });
});
