sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel"
], function (BaseController, JSONModel) {
    "use strict";

    return BaseController.extend("uim.apm.controller.Login", {
        onInit: function () {
            this.setModel(new JSONModel({ username: "", password: "", message: "", busy: false, demo: false }), "view");
            this.getRouter().getRoute("login").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            var view = this.getModel("view");
            view.setProperty("/password", "");
            view.setProperty("/message", "");
            view.setProperty("/demo", this.api.isMock());
            if (this.getModel("session").getProperty("/authenticated")) {
                this.getRouter().navTo("overview", {}, true);
                return;
            }
            setTimeout(function () { this.byId("username").focus(); }.bind(this), 300);
        },

        onLogin: function () {
            var view = this.getModel("view");
            var username = (view.getProperty("/username") || "").trim();
            var password = view.getProperty("/password") || "";
            if (!username || !password) {
                view.setProperty("/message", this.text("login.missing"));
                return;
            }
            view.setProperty("/busy", true);
            view.setProperty("/message", "");
            var component = this.getOwnerComponent();
            this.api.login(username, password).then(function (result) {
                component.setUser(result.user);
                view.setProperty("/password", "");
                var target = component.takeReturnHash();
                if (target && target !== "login") {
                    component.getRouter().navTo("overview", {}, true);
                    window.location.hash = "#/" + target;
                } else {
                    component.getRouter().navTo("overview", {}, true);
                }
            }).catch(function (err) {
                var key = "error." + err.code;
                view.setProperty("/message", this.getBundle().hasText(key) ? this.text(key) : err.message);
                view.setProperty("/password", "");
                this.byId("password").focus();
            }.bind(this)).finally(function () {
                view.setProperty("/busy", false);
            });
        },

        /** Behind the approuter, any protected URL starts the XSUAA logon flow. */
        onSso: function () {
            window.location.href = "/";
        },

        onLanguage: function (event) {
            var lang = event.getParameter("item").getKey();
            window.localStorage.setItem("uim.apm.language", lang);
            window.location.reload();
        },

        onHelp: function () {
            this.getRouter().navTo("help", { topic: "logon" });
        }
    });
});
