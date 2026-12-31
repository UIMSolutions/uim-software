sap.ui.define([
    "uim/etd/controller/BaseController",
    "sap/ui/core/routing/HashChanger",
    "sap/ui/model/json/JSONModel"
], function (BaseController, HashChanger, JSONModel) {
    "use strict";

    return BaseController.extend("uim.etd.controller.Login", {
        helpTopic: "signIn",

        onInit: function () {
            this.setModel(new JSONModel({
                username: "", password: "", busy: false, state: "None", message: "", messageType: "Information",
                language: window.etdLanguages.current
            }), "login");
            this.getRouter().getRoute("login").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (this.session.mustChangePassword()) {
                this._changeInitialPassword();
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
                const response = await this.session.login(d.username.trim(), d.password);
                login.setData(Object.assign(login.getData(), { password: "", state: "None", message: "" }));
                // The language of the user profile applies unless another one was chosen in this browser.
                const languages = window.etdLanguages;
                if (response.language && response.language !== languages.current && !languages.isChosen()) {
                    languages.choose(response.language);
                    window.location.reload();
                    return;
                }
                if (this.session.mustChangePassword()) {
                    this._changeInitialPassword();
                } else {
                    this._enter();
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

        /** Opens the page requested before sign-in, or the home page. */
        _enter: function () {
            const target = this.getOwnerComponent().takeReturnHash();
            if (target) {
                HashChanger.getInstance().replaceHash(target);
            } else {
                this.getRouter().navTo("launchpad", {}, true);
            }
        },

        _changeInitialPassword: function () {
            this.getOwnerComponent().getRootControl().getController().openChangePassword(true, () => this._enter());
        },

        onLanguageChange: function (event) {
            window.etdLanguages.choose(event.getParameter("selectedItem").getKey());
            window.location.reload();
        },

        onContinueXsuaa: function () {
            window.location.reload();
        }
    });
});
