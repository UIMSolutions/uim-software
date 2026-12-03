sap.ui.define([
    "uim/ewm/controller/BaseController",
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
        ["entity_planning-areas", "sap-icon://map-2"],
        ["entity_sop-cycles", "sap-icon://synchronize"],
        ["entity_demand-plans", "sap-icon://trend-up"],
        ["entity_supply-plans", "sap-icon://supplier"],
        ["entity_inventory-plans", "sap-icon://inventory"],
        ["entity_response-plans", "sap-icon://sales-order"],
        ["entity_scenarios", "sap-icon://simulate"],
        ["entity_workspaces", "sap-icon://collaborate"],
        ["lifecycle", "sap-icon://process"],
        ["consensusGate", "sap-icon://approvals"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];


    return BaseController.extend("uim.ewm.controller.Help", {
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
