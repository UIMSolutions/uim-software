sap.ui.define([
    "uim/ewm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "uim/ewm/model/languages"
], function (BaseController, JSONModel, languages) {
    "use strict";

    // Topic → icon. Texts live in i18n (help.<topic>.title / help.<topic>.body), so help follows the language.
    // The bodies exist in English and German; other languages show the English text with a notice.
    const TOPICS = [
        ["gettingStarted", "sap-icon://home"],
        ["signIn", "sap-icon://log"],
        ["launchpad", "sap-icon://grid"],
        ["listReport", "sap-icon://list"],
        ["objectPage", "sap-icon://detail-view"],
        ["entity_warehouses", "sap-icon://factory"],
        ["entity_storage-bins", "sap-icon://grid"],
        ["entity_products", "sap-icon://product"],
        ["entity_stock-items", "sap-icon://inventory"],
        ["entity_handling-units", "sap-icon://tag"],
        ["entity_inbound-deliveries", "sap-icon://inbox"],
        ["entity_outbound-deliveries", "sap-icon://shipping-status"],
        ["entity_warehouse-tasks", "sap-icon://task"],
        ["entity_resources", "sap-icon://machine"],
        ["entity_physical-inventories", "sap-icon://checklist-item"],
        ["lifecycle", "sap-icon://process"],
        ["strategies", "sap-icon://split"],
        ["goodsIssueGate", "sap-icon://approvals"],
        ["iam", "sap-icon://key-user-settings"],
        ["roles", "sap-icon://role"],
        ["settings", "sap-icon://action-settings"],
        ["api", "sap-icon://source-code"]
    ];

    const TRANSLATED_BODIES = ["en", "de"];

    return BaseController.extend("uim.ewm.controller.Help", {
        onInit: function () {
            this.setModel(new JSONModel({ topics: [], current: {} }), "help");
            this.getRouter().getRoute("help").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const wanted = event.getParameter("arguments").topic || "gettingStarted";
            const key = TOPICS.some((t) => t[0] === wanted) ? wanted : "gettingStarted";
            const topics = TOPICS.map(([k, icon]) => ({ key: k, icon: icon, title: this.text("help." + k + ".title"), selected: k === key }));
            this.getModel("help").setData({ topics: topics, current: this._topic(key),
                englishOnly: TRANSLATED_BODIES.indexOf(languages.current()) < 0 });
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
