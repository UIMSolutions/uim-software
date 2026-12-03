sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Theming"
], function (BaseController, JSONModel, Theming) {
    "use strict";

    return BaseController.extend("uim.apm.controller.Profile", {
        onInit: function () {
            this.setModel(new JSONModel({ current: "", next: "", repeat: "", states: {}, stateTexts: {} }), "view");
            this.getRouter().getRoute("profile").attachPatternMatched(function () {
                this.setNavKey("profile");
            }, this);
        },

        rolesText: function (roles) {
            return (roles || []).map(function (r) { return this.formatter.roleText(this.getBundle(), r); }, this).join(", ");
        },

        /** Language switch reloads so that all texts, formats and the backend messages follow. */
        onLanguage: function (event) {
            window.localStorage.setItem("uim.apm.language", event.getParameter("selectedItem").getKey());
            window.location.reload();
        },

        onTheme: function (event) {
            var theme = event.getParameter("selectedItem").getKey();
            window.localStorage.setItem("uim.apm.theme", theme);
            Theming.setTheme(theme);
        },

        onChangePassword: function () {
            var view = this.getModel("view");
            var d = view.getData();
            view.setProperty("/states", {});
            if (!d.current || !d.next) {
                this.toast("detail.fillRequired");
                return;
            }
            if (d.next !== d.repeat) {
                view.setProperty("/states", { password: "Error" });
                view.setProperty("/stateTexts", { password: this.text("profile.mismatch") });
                return;
            }
            this.api.put("/api/v1/auth/password", { currentPassword: d.current, newPassword: d.next }).then(function () {
                view.setData({ current: "", next: "", repeat: "", states: {}, stateTexts: {} });
                this.toast("profile.passwordChanged");
            }.bind(this)).catch(function (err) {
                var states = {}, texts = {};
                (err.details || []).forEach(function (x) {
                    states[x.target] = "Error";
                    texts[x.target] = this.getBundle().hasText("validation." + x.code) ? this.text("validation." + x.code) : x.code;
                }, this);
                view.setProperty("/states", states);
                view.setProperty("/stateTexts", texts);
                this.showError(err);
            }.bind(this));
        }
    });
});
