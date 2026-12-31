sap.ui.define([
    "uim/ps/controller/BaseController",
    "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
    "use strict";

    // Topic → icon. Texts live in i18n (help.<topic>.title / help.<topic>.body), so help is bilingual.
    const TOPICS = [
        ["gettingStarted", "sap-icon://home"],
        ["signIn", "sap-icon://log"],
        ["tenancy", "sap-icon://building"],
        ["launchpad", "sap-icon://grid"],
        ["search", "sap-icon://search"],
        ["notifications", "sap-icon://bell"],
        ["listReport", "sap-icon://list"],
        ["objectPage", "sap-icon://detail-view"],
        ["projects", "sap-icon://project-definition-triangle-2"],
        ["structure", "sap-icon://org-chart"],
        ["activities", "sap-icon://activity-2"],
        ["milestones", "sap-icon://flag"],
        ["costs", "sap-icon://money-bills"],
        ["budgets", "sap-icon://wallet"],
        ["roles", "sap-icon://role"],
        ["iam", "sap-icon://key-user-settings"],
        ["tenants", "sap-icon://company-view"],
        ["profile", "sap-icon://person-placeholder"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];
    // Context help of list reports and object pages (helpTopic "entity_<set>") → domain topic.
    const ALIASES = {
        "entity_projects": "projects",
        "entity_wbs-elements": "structure",
        "entity_network-activities": "activities",
        "entity_milestones": "milestones",
        "entity_costs": "costs",
        "entity_budgets": "budgets"
    };

    return BaseController.extend("uim.ps.controller.Help", {
        onInit: function () {
            this.setModel(new JSONModel({ topics: [], current: {} }), "help");
            this.getRouter().getRoute("help").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const requested = event.getParameter("arguments").topic || "gettingStarted";
            const wanted = ALIASES[requested] || requested;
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
