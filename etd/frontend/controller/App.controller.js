sap.ui.define([
    "uim/etd/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment",
    "sap/m/ActionSheet",
    "sap/m/Button",
    "sap/m/ResponsivePopover",
    "sap/m/List",
    "sap/m/StandardListItem",
    "sap/ui/core/Theming",
    "uim/etd/model/attention"
], function (BaseController, JSONModel, Fragment, ActionSheet, Button, ResponsivePopover, List, StandardListItem, Theming, ATTENTION) {
    "use strict";

    return BaseController.extend("uim.etd.controller.App", {
        onInit: function () {
            this.getView().addStyleClass(this.getOwnerComponent().getContentDensityClass());
            this.setModel(new JSONModel({ busy: true, showNav: false }), "app");
            this.getOwnerComponent().whenReady().finally(() => this.getModel("app").setProperty("/busy", false));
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
            const alerts = this.getModel("overview").getProperty("/attention") || {};
            const items = ATTENTION.filter((a) => alerts[a.key] > 0);

            const list = new List({ noDataText: this.text("alerts.none") });
            items.forEach((a) => list.addItem(new StandardListItem({
                title: this.text("alerts." + a.key, [alerts[a.key]]),
                icon: a.icon,
                type: "Navigation",
                highlight: a.type,
                press: () => {
                    popover.close();
                    const query = {};
                    if (a.status) query.status = a.status;
                    if (a.search) query.search = a.search;
                    this.getRouter().navTo("list", { set: a.set, "?query": query });
                }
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
                this._settings = await Fragment.load({ id: this.getView().getId(), name: "uim.etd.view.fragments.Settings", controller: this });
                this.getView().addDependent(this._settings);
            }
            this.setModel(new JSONModel({
                language: window.etdLanguages.current,
                theme: Theming.getTheme()
            }), "settings");
            this._settings.open();
        },

        onSaveSettings: async function () {
            const s = this.getModel("settings").getData();
            const languageChanged = s.language !== window.etdLanguages.current;
            window.etdLanguages.choose(s.language);
            localStorage.setItem("etd.theme", s.theme);
            Theming.setTheme(s.theme);
            this._settings.close();
            if (languageChanged) {
                if (this.getModel("session").getProperty("/localLogin")) {
                    // also keep it in the user profile, for other browsers
                    await this.api.patch("auth/me", { language: s.language }).catch((e) => this.showError(e));
                }
                // reload so that all texts, formats and server messages switch consistently
                window.location.reload();
            }
        },

        onCloseSettings: function () {
            this._settings.close();
        },

        // --- Change password ----------------------------------------------------------------
        onOpenChangePassword: function () {
            return this.openChangePassword(false);
        },

        /**
         * With `mandatory` (initial or reset password) the dialog can only be left by changing the password or
         * signing out. `done` is called after the change.
         */
        openChangePassword: async function (mandatory, done) {
            this._passwordDone = done;
            this._passwordMandatory = mandatory;
            if (!this._password) {
                this._password = await Fragment.load({ id: this.getView().getId(), name: "uim.etd.view.fragments.ChangePassword", controller: this });
                this.getView().addDependent(this._password);
                this._password.setEscapeHandler((escape) => {
                    escape.reject();
                    this.onClosePassword();
                });
            }
            this.setModel(new JSONModel({ current: "", next: "", repeat: "", error: "", mandatory: mandatory }), "pw");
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
                this.setModel(new JSONModel(), "pw");
                if (this._passwordDone) this._passwordDone();
                this.toast("password.changed");
            } catch (e) {
                pw.setProperty("/error", [e.message].concat((e.details || []).map((x) => x.message)).join(" "));
            }
        },

        onClosePassword: function () {
            this._password.close();
            if (this._passwordMandatory) {
                this.onLogout();
            }
        }
    });
});
