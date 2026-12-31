sap.ui.define([
    "uim/defense/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment",
    "sap/m/ActionSheet",
    "sap/m/Button",
    "sap/m/ResponsivePopover",
    "sap/m/List",
    "sap/m/StandardListItem",
    "sap/ui/core/Theming",
    "uim/defense/model/languages"
], function (BaseController, JSONModel, Fragment, ActionSheet, Button, ResponsivePopover, List, StandardListItem, Theming, languages) {
    "use strict";

    return BaseController.extend("uim.defense.controller.App", {
        onInit: function () {
            this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
            this.setModel(new JSONModel({ busy: true, showNav: false }), "app");
            this.getOwnerComponent().whenReady().finally(() => this.getModel("app").setProperty("/busy", false));
            this.getOwnerComponent().getEventBus().subscribe("session", "passwordRequired", this.onOpenChangePassword, this);
            this.getRouter().attachRouteMatched((event) => {
                const name = event.getParameter("name");
                this.getModel("app").setProperty("/showNav", name !== "launchpad" && name !== "login");
                document.title = this.text("appTitle");
            });
        },

        onAvatarPressed: function (event) {
            const avatar = event.getParameter("avatar");
            if (!this._userMenu) {
                this._userMenu = new ActionSheet({
                    title: "{session>/user/displayName}",
                    showCancelButton: true,
                    placement: "Bottom",
                    buttons: [
                        new Button({ text: "{i18n>shell.settings}", icon: "sap-icon://action-settings", press: this.onOpenSettings.bind(this) }),
                        new Button({ text: "{i18n>shell.changePassword}", icon: "sap-icon://key", visible: "{session>/localLogin}", press: this.onOpenChangePassword.bind(this) }),
                        new Button({ text: "{i18n>shell.users}", icon: "sap-icon://group", visible: "{session>/can/admin}", press: () => this.getRouter().navTo("users") }),
                        new Button({ text: "{i18n>shell.help}", icon: "sap-icon://sys-help", press: this.onHelp.bind(this) }),
                        new Button({ text: "{i18n>shell.logout}", icon: "sap-icon://log", press: this.onLogout.bind(this) })
                    ]
                });
                this.getView().addDependent(this._userMenu);
            }
            this._userMenu.openBy(avatar);
        },

        onNotifications: function (event) {
            const source = event.getParameter("button");
            const alerts = this.getModel("overview").getProperty("/alerts") || {};
            const items = [
                { key: "criticalReadiness", set: "readiness", icon: "sap-icon://status-critical" },
                { key: "overdueMaintenance", set: "maintenance-tasks", icon: "sap-icon://wrench" },
                { key: "syncConflicts", set: "offline-sync-records", icon: "sap-icon://synchronize" }
            ].filter((a) => alerts[a.key] > 0);

            const list = new List({ noDataText: this.text("alerts.none") });
            items.forEach((a) => list.addItem(new StandardListItem({
                title: this.text("alerts." + a.key, [alerts[a.key]]),
                icon: a.icon,
                type: "Navigation",
                highlight: "Error",
                press: () => { popover.close(); this.getRouter().navTo("list", { set: a.set }); }
            })));
            const popover = new ResponsivePopover({
                title: this.text("alerts.title"),
                placement: "Bottom",
                contentWidth: "22rem",
                content: [list],
                afterClose: () => popover.destroy()
            });
            this.getView().addDependent(popover);
            popover.openBy(source);
        },

        onLogout: async function () {
            await this.session.logout();
            this.getRouter().navTo("login", {}, true);
        },

        // --- Settings (language, theme) ---------------------------------------------------
        onOpenSettings: async function () {
            if (!this._settings) {
                this._settings = await Fragment.load({ id: this.getView().getId(), name: "uim.defense.view.fragments.Settings", controller: this });
                this.getView().addDependent(this._settings);
            }
            this.setModel(new JSONModel({
                language: languages.current(),
                theme: Theming.getTheme()
            }), "settings");
            this._settings.open();
        },

        onSaveSettings: function () {
            const s = this.getModel("settings").getData();
            const languageChanged = s.language !== languages.current();
            localStorage.setItem("defense.language", s.language);
            localStorage.setItem("defense.theme", s.theme);
            Theming.setTheme(s.theme);
            this._settings.close();
            if (languageChanged) {
                // reload so that all texts, formats and server messages switch consistently
                window.location.reload();
            }
        },

        onCloseSettings: function () {
            this._settings.close();
        },

        // --- Change password ----------------------------------------------------------------
        onOpenChangePassword: async function () {
            if (!this._password) {
                this._password = await Fragment.load({ id: this.getView().getId(), name: "uim.defense.view.fragments.ChangePassword", controller: this });
                this.getView().addDependent(this._password);
                this._password.setEscapeHandler((promise) => { promise.reject(); this.onClosePassword(); });
            }
            this.setModel(new JSONModel({ current: "", next: "", repeat: "", error: "",
                required: this.session.mustChangePassword()
            }), "pw");
            this._password.open();
        },

        onSavePassword: async function () {
            const pw = this.getModel("pw");
            const d = pw.getData();
            if (d.next !== d.repeat) {
                pw.setProperty("/error", this.text("password.mismatch"));
                return;
            }
            try {
                await this.session.changePassword(d.current, d.next);
                this._password.close();
                this.toast("password.changed");
                if (d.required) {
                    this.getRouter().navTo("launchpad", {}, true);
                }
            } catch (e) {
                pw.setProperty("/error", [e.message].concat((e.details || []).map((x) => x.message)).join(" "));
            }
        },

        /** Cancelling a required change signs out: the initial password gives no access to data. */
        onClosePassword: function () {
            this._password.close();
            if (this.session.mustChangePassword()) {
                this.onLogout();
            }
        }
    });
});
