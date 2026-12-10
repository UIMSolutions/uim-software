sap.ui.define([
    "uim/siem/controller/BaseController",
    "sap/ui/core/routing/HashChanger",
    "sap/ui/model/json/JSONModel",
    "sap/base/i18n/Localization"
], function (BaseController, HashChanger, JSONModel, Localization) {
    "use strict";

    return BaseController.extend("uim.siem.controller.Login", {
        helpTopic: "signIn",

        onInit: function () {
            this.setModel(new JSONModel({
                tenant: this.session.lastTenant(), username: "", password: "", busy: false, state: "None", message: "", messageType: "Information",
                language: Localization.getLanguage().slice(0, 2)
            }), "login");
            this.getRouter().getRoute("login").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (this.session.isAuthenticated()) {
                this.getRouter().navTo("launchpad", {}, true);
                return;
            }
            const login = this.getModel("login");
            login.setProperty("/password", "");
            const notice = this.getModel("session").getProperty("/notice");
            login.setProperty("/message", notice ? this.text("login." + notice) : "");
            login.setProperty("/messageType", "Warning");
            const first = login.getProperty("/tenant") || !this.getModel("session").getProperty("/multiTenant") ? "username" : "tenant";
            setTimeout(() => { const input = this.byId(first); if (input) input.focus(); }, 300);
        },

        onLogin: async function () {
            const login = this.getModel("login");
            const d = login.getData();
            if (!d.username || !d.password) {
                login.setProperty("/state", "Error");
                login.setProperty("/message", this.text("login.missing"));
                login.setProperty("/messageType", "Error");
                return;
            }
            login.setProperty("/busy", true);
            try {
                await this.session.login(d.tenant, d.username.trim(), d.password);
                login.setData(Object.assign(login.getData(), { password: "", state: "None", message: "" }));
                const target = this.getOwnerComponent().takeReturnHash();
                if (target) {
                    HashChanger.getInstance().replaceHash(target);
                } else {
                    this.getRouter().navTo("launchpad", {}, true);
                }
            } catch (e) {
                login.setProperty("/state", "Error");
                login.setProperty("/message", e.message);
                login.setProperty("/messageType", e.status === 423 ? "Warning" : "Error");
                login.setProperty("/password", "");
            } finally {
                login.setProperty("/busy", false);
            }
        },

        onLanguageChange: function (event) {
            localStorage.setItem("siem.language", event.getParameter("selectedItem").getKey());
            window.location.reload();
        },

        onContinueXsuaa: function () {
            window.location.reload();
        }
    });
});
