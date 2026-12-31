sap.ui.define([
    "uim/defense/controller/BaseController",
    "sap/ui/core/routing/HashChanger",
    "sap/ui/model/json/JSONModel",
    "uim/defense/model/languages"
], function (BaseController, HashChanger, JSONModel, languages) {
    "use strict";

    return BaseController.extend("uim.defense.controller.Login", {
        helpTopic: "signIn",

        onInit: function () {
            this.setModel(new JSONModel({
                username: "", password: "", busy: false, state: "None", message: "", messageType: "Information",
                language: languages.current()
            }), "login");
            this.getRouter().getRoute("login").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (this.session.mustChangePassword()) {
                this._requirePasswordChange();
                return;
            }
            if (this.session.isAuthenticated()) {
                this.getRouter().navTo("launchpad", {}, true);
                return;
            }
            const login = this.getModel("login");
            login.setProperty("/password", "");
            const notice = this.getModel("session").getProperty("/notice");
            login.setProperty("/message", notice ? this.text("login." + notice) : "");
            login.setProperty("/messageType", "Warning");
            setTimeout(() => { const input = this.byId("username"); if (input) input.focus(); }, 300);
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
                await this.session.login(d.username.trim(), d.password);
                login.setData(Object.assign(login.getData(), { password: "", state: "None", message: "" }));
                if (this.session.mustChangePassword()) {
                    this._requirePasswordChange();
                    return;
                }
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

        /** The dialog belongs to the shell (App controller); it navigates to the home page when done. */
        _requirePasswordChange: function () {
            this.getOwnerComponent().getEventBus().publish("session", "passwordRequired");
        },

        onLanguageChange: function (event) {
            localStorage.setItem("defense.language", event.getParameter("selectedItem").getKey());
            window.location.reload();
        },

        onContinueXsuaa: function () {
            window.location.reload();
        }
    });
});
