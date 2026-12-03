sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "uim/apm/model/entities"
], function (BaseController, JSONModel, entities) {
    "use strict";

    // Topic order and icons; texts come from i18n (help.<key>.title / help.<key>.text).
    var TOPICS = [
        ["gettingStarted", "sap-icon://begin"], ["logon", "sap-icon://key"], ["navigation", "sap-icon://menu"],
        ["overview", "sap-icon://home"], ["equipment", "sap-icon://machine"], ["models", "sap-icon://product"],
        ["locations", "sap-icon://functional-location"], ["failure-modes", "sap-icon://quality-issue"],
        ["assessments", "sap-icon://inspection"], ["functions", "sap-icon://process"],
        ["indicators", "sap-icon://measurement-document"], ["instructions", "sap-icon://work-history"],
        ["roles", "sap-icon://group"], ["profile", "sap-icon://person-placeholder"],
        ["shortcuts", "sap-icon://keyboard-and-mouse"], ["api", "sap-icon://source-code"], ["administration", "sap-icon://settings"]
    ];

    return BaseController.extend("uim.apm.controller.Help", {
        onInit: function () {
            this.setModel(new JSONModel({ topics: [], current: {} }), "view");
            this.getRouter().getRoute("help").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            this.setNavKey("help");
            var key = event.getParameter("arguments").topic || "gettingStarted";
            if (!TOPICS.some(function (t) { return t[0] === key; })) { key = "gettingStarted"; }
            this._show(key);
        },

        _show: function (key) {
            var authenticated = this.getModel("session").getProperty("/authenticated");
            var topics = TOPICS.map(function (t) {
                return { key: t[0], icon: t[1], title: this.text("help." + t[0] + ".title"), selected: t[0] === key };
            }, this);
            this.getModel("view").setData({
                topics: topics,
                current: {
                    key: key,
                    title: this.text("help." + key + ".title"),
                    text: this.text("help." + key + ".text"),
                    canOpen: authenticated && entities.has(key)
                }
            });
        },

        onTopic: function (event) {
            var key = event.getParameter("listItem").data("topic");
            this.getRouter().navTo("help", { topic: key }, true);
        },

        onOpenTopic: function () {
            this.getRouter().navTo("list", { entity: this.getModel("view").getProperty("/current/key") });
        },

        onClose: function () {
            this.navBack(this.getModel("session").getProperty("/authenticated") ? "overview" : "login");
        }
    });
});
