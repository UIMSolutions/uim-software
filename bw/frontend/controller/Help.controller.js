sap.ui.define([
    "uim/bw/controller/BaseController",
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
        ["versions", "sap-icon://history"],
        ["modeling", "sap-icon://dimension"],
        ["integration", "sap-icon://process"],
        ["monitor", "sap-icon://line-chart-time-axis"],
        ["analytics", "sap-icon://business-objects-experience"],
        ["planning", "sap-icon://simulate"],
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
        "entity_info-areas": "modeling",
        "entity_info-objects": "modeling",
        "entity_hierarchies": "modeling",
        "entity_adsos": "modeling",
        "entity_composite-providers": "modeling",
        "entity_open-hub-destinations": "integration",
        "entity_data-sources": "integration",
        "entity_transformations": "integration",
        "entity_data-transfer-processes": "integration",
        "entity_process-chains": "integration",
        "entity_data-flows": "integration",
        "entity_run-logs": "monitor",
        "entity_queries": "analytics",
        "entity_api-definitions": "analytics",
        "entity_planning-objects": "planning",
        "entity_analysis-authorizations": "roles"
    };

    return BaseController.extend("uim.bw.controller.Help", {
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
