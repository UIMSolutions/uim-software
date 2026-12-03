sap.ui.define([
    "sap/ui/core/mvc/Controller",
    "sap/ui/core/UIComponent",
    "sap/ui/core/routing/History",
    "sap/m/MessageBox",
    "sap/m/MessageToast",
    "uim/apm/model/formatter",
    "uim/apm/model/api"
], function (Controller, UIComponent, History, MessageBox, MessageToast, formatter, Api) {
    "use strict";

    return Controller.extend("uim.apm.controller.BaseController", {
        formatter: formatter,
        api: Api,

        getRouter: function () {
            return UIComponent.getRouterFor(this);
        },

        getModel: function (name) {
            return this.getView().getModel(name) || this.getOwnerComponent().getModel(name);
        },

        setModel: function (model, name) {
            return this.getView().setModel(model, name);
        },

        getBundle: function () {
            return this.getOwnerComponent().getBundle();
        },

        text: function (key, args) {
            return this.getBundle().getText(key, args);
        },

        /** False while the router guard redirects an anonymous user to the logon page. */
        isAuthenticated: function () {
            return !!this.getModel("session").getProperty("/authenticated");
        },

        can: function (permission) {
            return !!this.getModel("session").getProperty("/permissions/" + permission);
        },

        /** Highlights the matching entry in the side navigation. */
        setNavKey: function (key) {
            this.getModel("ui").setProperty("/navKey", key);
        },

        navBack: function (fallbackRoute, params) {
            if (History.getInstance().getPreviousHash() !== undefined) {
                window.history.go(-1);
            } else {
                this.getRouter().navTo(fallbackRoute || "overview", params || {}, true);
            }
        },

        toast: function (key, args) {
            MessageToast.show(this.text(key, args));
        },

        /** Shows a backend error with translated field details. */
        showError: function (err) {
            if (!err || err.status === 401) {
                return;
            }
            var bundle = this.getBundle();
            var lines = (err.details || []).map(function (d) {
                var field = d.target && bundle.hasText("field." + d.target) ? bundle.getText("field." + d.target) : (d.target || "");
                var reason = bundle.hasText("validation." + d.code) ? bundle.getText("validation." + d.code) : d.code;
                return field ? field + ": " + reason : reason;
            });
            var title = bundle.hasText("error." + err.code) ? bundle.getText("error." + err.code) : (err.message || bundle.getText("error.internal"));
            MessageBox.error(title, { details: lines.length ? lines.join("\n") : undefined });
        },

        enumText: function (enumName, value) {
            return formatter.enumText(this.getBundle(), enumName, value);
        }
    });
});
