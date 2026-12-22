sap.ui.define([
    "uim/asp/controller/BaseController",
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
        ["assetRegister", "sap-icon://factory"],
        ["locations", "sap-icon://functional-location"],
        ["models", "sap-icon://product"],
        ["equipment", "sap-icon://machine"],
        ["criticality", "sap-icon://warning"],
        ["fmea", "sap-icon://quality-issue"],
        ["instructions", "sap-icon://wrench"],
        ["condition", "sap-icon://line-chart"],
        ["files", "sap-icon://attachment"],
        ["roles", "sap-icon://role"],
        ["iam", "sap-icon://key-user-settings"],
        ["tenants", "sap-icon://company-view"],
        ["profile", "sap-icon://person-placeholder"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];
    // Context help of list reports and object pages (helpTopic "entity_<set>") → domain topic.
    const ALIASES = {
        "entity_locations": "locations",
        "entity_models": "models",
        "entity_equipment": "equipment",
        "entity_functions": "fmea",
        "entity_failure-modes": "fmea",
        "entity_assessments": "criticality",
        "entity_instructions": "instructions",
        "entity_indicators": "condition"
    };

    return BaseController.extend("uim.asp.controller.Help", {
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
