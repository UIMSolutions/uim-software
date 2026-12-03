sap.ui.define([
    "uim/alm/controller/BaseController",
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
        ["entity_solutions", "sap-icon://product"],
        ["entity_projects", "sap-icon://capital-projects"],
        ["entity_tasks", "sap-icon://task"],
        ["entity_test-plans", "sap-icon://checklist-2"],
        ["entity_test-cases", "sap-icon://inspection"],
        ["entity_defects", "sap-icon://quality-issue"],
        ["entity_releases", "sap-icon://shipping-status"],
        ["entity_deployments", "sap-icon://upload-to-cloud"],
        ["entity_environments", "sap-icon://it-system"],
        ["entity_alerts", "sap-icon://alert"],
        ["lifecycle", "sap-icon://process"],
        ["qualityGate", "sap-icon://approvals"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];


    return BaseController.extend("uim.alm.controller.Help", {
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
