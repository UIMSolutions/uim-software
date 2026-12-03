sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/m/ActionSheet",
    "sap/m/Button",
    "sap/ui/Device",
    "uim/apm/model/entities"
], function (BaseController, ActionSheet, Button, Device, entities) {
    "use strict";

    return BaseController.extend("uim.apm.controller.App", {
        onInit: function () {
            // Fiori content density: cozy for touch devices, compact for mouse/keyboard.
            this.getView().addStyleClass(Device.support.touch ? "sapUiSizeCozy" : "sapUiSizeCompact");
            this.getRouter().attachRouteMatched(this._onRouteMatched, this);
        },

        _onRouteMatched: function (event) {
            var name = event.getParameter("name");
            var args = event.getParameter("arguments");
            this.getModel("ui").setProperty("/navKey", args.entity || name);
            this._lastRoute = { name: name, args: args };
            if (Device.system.phone) {
                this.getModel("ui").setProperty("/sideExpanded", false);
            }
        },

        onToggleSideNavigation: function () {
            var ui = this.getModel("ui");
            ui.setProperty("/sideExpanded", !ui.getProperty("/sideExpanded"));
        },

        onHome: function () {
            this.getRouter().navTo(this.getModel("session").getProperty("/authenticated") ? "overview" : "login");
        },

        onNavigationSelect: function (event) {
            var key = event.getParameter("item").getKey();
            if (entities.has(key)) {
                this.getRouter().navTo("list", { entity: key });
            } else if (key === "users" || key === "profile" || key === "overview") {
                this.getRouter().navTo(key);
            } else if (key === "help") {
                this.getRouter().navTo("help", { topic: "gettingStarted" });
            }
        },

        /** Context-sensitive help: opens the topic matching the current page. */
        onHelp: function () {
            var r = this._lastRoute || { name: "overview", args: {} };
            var topic = r.args.entity || ({ users: "roles", profile: "profile", login: "logon", overview: "overview" })[r.name] || "gettingStarted";
            this.getRouter().navTo("help", { topic: topic });
        },

        onAvatarPressed: function (event) {
            var source = event.getParameter("avatar") || event.getSource();
            if (!this._userMenu) {
                this._userMenu = new ActionSheet({
                    title: "{session>/user/displayName}",
                    showCancelButton: true,
                    placement: "Bottom",
                    buttons: [
                        new Button({ text: "{i18n>nav.profile}", icon: "sap-icon://person-placeholder", press: this._go.bind(this, "profile") }),
                        new Button({ text: "{i18n>nav.users}", icon: "sap-icon://group", visible: "{session>/permissions/admin}", press: this._go.bind(this, "users") }),
                        new Button({ text: "{i18n>nav.help}", icon: "sap-icon://sys-help", press: this.onHelp.bind(this) }),
                        new Button({ text: "{i18n>logout}", icon: "sap-icon://log", press: this.onLogout.bind(this) })
                    ]
                });
                this.getView().addDependent(this._userMenu);
            }
            this._userMenu.openBy(source);
        },

        _go: function (route) {
            this.getRouter().navTo(route);
        },

        onLogout: function () {
            var component = this.getOwnerComponent();
            var xsuaa = this.getModel("session").getProperty("/authConfig/mode") === "xsuaa";
            this.api.logout().then(function () {
                component.clearUser();
                if (xsuaa) {
                    window.location.href = "/logout"; // approuter logout endpoint
                } else {
                    component.getRouter().navTo("login", {}, true);
                }
            });
        }
    });
});
