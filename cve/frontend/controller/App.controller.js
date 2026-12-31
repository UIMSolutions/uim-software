sap.ui.define([
    "sap/ui/core/mvc/Controller",
    "sap/ui/model/json/JSONModel",
    "sap/ui/Device",
    "uim/cve/model/api",
    "uim/cve/model/dialogs",
    "uim/cve/model/session",
    "uim/cve/model/texts"
], function (Controller, JSONModel, Device, api, dialogs, session, texts) {
    "use strict";

    return Controller.extend("uim.cve.controller.App", {
        onInit: function () {
            this._app = new JSONModel({ languages: texts.languages, language: texts.current(), section: "overview" });
            this.getView().setModel(this._app, "app");
            // The menu makes room on narrow screens.
            this._fit = () => this.byId("toolPage").setSideExpanded(window.innerWidth >= 1024);
            this._fit();
            Device.resize.attachHandler(this._fit);
            // The user's own language arrives with the sign-in.
            session.model.bindProperty("/ready").attachChange(() => this._app.setProperty("/language", texts.current()));
            this.getOwnerComponent().getRouter().attachRouteMatched((event) => {
                const name = event.getParameter("name");
                this._app.setProperty("/section", name === "vulnerability" ? "vulnerabilities" : name);
                this._app.setProperty("/language", texts.current());
            });
        },

        onExit: function () { Device.resize.detachHandler(this._fit); },

        onToggle: function () {
            const page = this.byId("toolPage");
            page.setSideExpanded(!page.getSideExpanded());
        },

        onNavigate: function (event) {
            this.getOwnerComponent().getRouter().navTo(event.getParameter("item").getKey());
            this._fit();
        },

        onLanguage: async function (event) {
            const language = event.getSource().getSelectedKey();
            await texts.setLanguage(language);
            if (session.isReady() && session.model.getProperty("/local")) {
                await api.patch("auth/me", { language: language }).catch(dialogs.showError);
            }
            // Texts of enumerations and dates come from formatters.
            const view = this.byId("pages").getCurrentPage();
            if (view && view.getModel()) {
                view.getModel().refresh(true);
            }
            this._app.refresh(true);
        },

        onProfile: async function () {
            const saved = await dialogs.form({
                title: texts.get("profile"),
                data: session.model.getProperty("/user"),
                fields: [
                    { name: "username", readOnly: true },
                    { name: "displayName", required: true },
                    { name: "email", type: "Email" }
                ],
                save: async (values) => {
                    await api.patch("auth/me", values);
                    await session.load();
                    return true;
                }
            });
            if (saved) {
                dialogs.toast("saved");
            }
        },

        onPassword: async function () {
            const changed = await dialogs.form({
                title: texts.get("changePassword"),
                hint: texts.get("passwordHint", [session.model.getProperty("/minPasswordLength")]),
                fields: [
                    { name: "currentPassword", type: "Password", required: true },
                    { name: "newPassword", type: "Password", required: true },
                    { name: "repeatPassword", type: "Password", required: true }
                ],
                save: async (values) => {
                    if (values.newPassword !== values.repeatPassword) {
                        const text = texts.get("passwordMismatch");
                        throw Object.assign(new Error(text), { details: [{ field: "repeatPassword", message: text }] });
                    }
                    await api.changePassword(values.currentPassword, values.newPassword);
                    return true;
                }
            });
            if (changed) {
                dialogs.toast("saved");
            }
        },

        onSignOut: async function () {
            if (!session.model.getProperty("/local")) {
                window.location.href = "/do/logout";
                return;
            }
            try {
                await api.logout();
            } catch (e) {
                // The session would still be alive: do not pretend otherwise.
                dialogs.showError(e);
                return;
            }
            // A full reload removes all data of this user from memory.
            window.location.replace("index.html");
        }
    });
});
