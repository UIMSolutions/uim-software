sap.ui.define([
    "sap/ui/core/mvc/Controller",
    "sap/ui/model/json/JSONModel",
    "uim/cve/model/api",
    "uim/cve/model/dialogs",
    "uim/cve/model/session",
    "uim/cve/model/texts"
], function (Controller, JSONModel, api, dialogs, session, texts) {
    "use strict";

    const EMPTY = { username: "", password: "", newPassword: "", repeatPassword: "", error: "" };

    return Controller.extend("uim.cve.controller.Login", {
        onInit: function () {
            this._model = new JSONModel(Object.assign({}, EMPTY));
            this.getView().setModel(this._model);
        },

        formatMessage: (pattern, value) => (pattern || "").replace("{0}", value),

        onSignIn: function () {
            this._run(async (data) => {
                await api.login(data.username, data.password);
                await session.load();
                if (session.isReady()) {
                    this._enter();
                }
            });
        },

        /** First sign-in: the initial password must be replaced before anything else. */
        onSetPassword: function () {
            this._run(async (data) => {
                if (data.newPassword !== data.repeatPassword) {
                    throw new Error(texts.get("passwordMismatch"));
                }
                await api.changePassword(data.password, data.newPassword);
                await session.load();
                this._enter();
            });
        },

        _enter: function () {
            this._model.setData(Object.assign({}, EMPTY));
            this.getOwnerComponent().enter();
        },

        _run: async function (work) {
            const view = this.getView();
            this._model.setProperty("/error", "");
            view.setBusy(true);
            try {
                await work(this._model.getData());
            } catch (e) {
                const detail = (e.details || [])[0];
                this._model.setProperty("/error", detail ? detail.message : dialogs.message(e));
            } finally {
                view.setBusy(false);
            }
        }
    });
});
