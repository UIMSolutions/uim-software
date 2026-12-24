sap.ui.define([
    "sap/ui/core/mvc/Controller",
    "sap/ui/core/routing/History",
    "sap/ui/core/UIComponent",
    "sap/m/MessageBox",
    "sap/m/MessageToast",
    "uim/ps/model/formatter",
    "uim/ps/model/api",
    "uim/ps/model/session"
], function (Controller, History, UIComponent, MessageBox, MessageToast, formatter, api, session) {
    "use strict";

    return Controller.extend("uim.ps.controller.BaseController", {
        formatter: formatter,
        api: api,
        session: session,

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
            return this.getOwnerComponent().getModel("i18n").getResourceBundle();
        },

        text: function (key, args) {
            return this.getBundle().getText(key, args);
        },

        /** Translated name of an authorization (i18n scope.<name>). */
        scopeText: function (scope) {
            const key = "scope." + scope;
            return this.getBundle().hasText(key) ? this.text(key) : scope;
        },

        scopeList: function (scopes) {
            return (scopes || []).map((s) => this.scopeText(s)).join(", ");
        },

        /** Title of an entity set (i18n entity.<set>.title). */
        setTitle: function (set, plural) {
            const key = "entity." + set + (plural === false ? ".singular" : ".title");
            return this.getBundle().hasText(key) ? this.text(key) : set;
        },

        meta: function (set) {
            return this.getModel("meta").getProperty("/bySet/" + set);
        },

        toast: function (key, args) {
            MessageToast.show(this.text(key, args));
        },

        /** Shows a backend error (localized by the server) with its field details. */
        showError: function (error) {
            if (!error || error.status === 401) {
                return;
            }
            const details = (error.details || []).map((d) => "• " + (d.field ? formatter.fieldLabel(this.getBundle(), d.field) + ": " : "") + d.message).join("\n");
            MessageBox.error(error.message || this.text("msg.unexpected"), {
                title: this.text("msg.errorTitle"),
                details: details || undefined
            });
        },

        /** One line of a backend error with its field messages (for message strips in dialogs). */
        errorText: function (error) {
            return [error.message].concat((error.details || []).map((d) => d.message)).filter(Boolean).join(" ");
        },

        confirm: function (messageKey, args) {
            return new Promise((resolve) => {
                MessageBox.confirm(this.text(messageKey, args), {
                    onClose: (action) => resolve(action === MessageBox.Action.OK)
                });
            });
        },

        navBack: function () {
            if (History.getInstance().getPreviousHash() !== undefined) {
                window.history.go(-1);
            } else {
                this.getRouter().navTo("launchpad", {}, true);
            }
        },

        onNavBack: function () {
            this.navBack();
        },

        /**
         * Opens a list report with an optional status and a field filter of the backend ("overdue=true"),
         * e.g. #/failure-modes?status=identified&overdue=true.
         */
        openFilteredList: function (set, status, filter) {
            const query = {};
            if (status) {
                query.status = status;
            }
            (filter || "").split("&").filter(Boolean).forEach((pair) => {
                const [key, value] = pair.split("=");
                if (key) {
                    query[key] = value || "";
                }
            });
            this.getRouter().navTo("list", Object.keys(query).length ? { set: set, "?query": query } : { set: set });
        },

        onNavHome: function () {
            this.getRouter().navTo("launchpad");
        },

        /** Context-sensitive help: opens the help topic of the current page. */
        onHelp: function (event) {
            const topic = (event && event.getSource().data && event.getSource().data("topic")) || this.helpTopic || "gettingStarted";
            this.getRouter().navTo("help", { topic: topic });
        }
    });
});
