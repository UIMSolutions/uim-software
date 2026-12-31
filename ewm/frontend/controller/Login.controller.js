sap.ui.define([
    "uim/ewm/controller/BaseController",
    "sap/ui/core/routing/HashChanger",
    "sap/ui/model/json/JSONModel",
    "uim/ewm/model/languages"
], function (BaseController, HashChanger, JSONModel, languages) {
    "use strict";

    return BaseController.extend("uim.ewm.controller.Login", {
        helpTopic: "signIn",

        onInit: function () {
            this.setModel(new JSONModel({
                username: "", password: "", next: "", repeat: "", askCurrent: true, busy: false, state: "None", message: "", messageType: "Information",
                language: languages.current()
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
            login.setProperty("/state", "None");
            if (this.getModel("session").getProperty("/passwordChangeRequired")) {
                this._askNewPassword(true);
                return;
            }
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
                this._accountLanguage = languages.resolve(response.language);
                if (response.user.mustChangePassword) {
                    this._askNewPassword(false);
                    return;
                }
                this._enter();
            } catch (e) {
                login.setProperty("/state", "Error");
                login.setProperty("/message", e.message);
                login.setProperty("/messageType", e.status === 423 ? "Warning" : "Error");
                login.setProperty("/password", "");
            } finally {
                login.setProperty("/busy", false);
            }
        },

        /** Initial or reset password: the user chooses a new one before anything else opens. */
        _askNewPassword: function (askCurrent) {
            const login = this.getModel("login");
            login.setData(Object.assign(login.getData(), {
                next: "", repeat: "", askCurrent: askCurrent, state: "None",
                message: this.text("password.mustChange"), messageType: "Information"
            }));
        },

        onSaveNewPassword: async function () {
            const login = this.getModel("login");
            const d = login.getData();
            if (d.next !== d.repeat) {
                login.setProperty("/message", this.text("password.mismatch"));
                login.setProperty("/messageType", "Error");
                return;
            }
            login.setProperty("/busy", true);
            try {
                await this.session.changePassword(d.password, d.next);
                this.toast("password.changed");
                this._enter();
            } catch (e) {
                login.setProperty("/message", this.errorText(e));
                login.setProperty("/messageType", "Error");
            } finally {
                login.setProperty("/busy", false);
            }
        },

        onCancelNewPassword: async function () {
            await this.session.logout();
            const login = this.getModel("login");
            login.setData(Object.assign(login.getData(), { password: "", next: "", repeat: "", message: "" }));
        },

        /** Opens the requested page, in the language of the account unless this browser has a choice of its own. */
        _enter: function () {
            const login = this.getModel("login");
            login.setData(Object.assign(login.getData(), { password: "", next: "", repeat: "", state: "None", message: "" }));
            const target = this.getOwnerComponent().takeReturnHash();
            if (target) {
                HashChanger.getInstance().replaceHash(target);
            } else {
                this.getRouter().navTo("launchpad", {}, true);
            }
            const language = this._accountLanguage;
            if (language && !languages.chosen()) {
                languages.choose(language);
                if (language !== languages.current()) {
                    window.location.reload();
                }
            }
        },

        onLanguageChange: function (event) {
            languages.choose(event.getParameter("selectedItem").getKey());
            window.location.reload();
        },

        onContinueXsuaa: function () {
            window.location.reload();
        }
    });
});
