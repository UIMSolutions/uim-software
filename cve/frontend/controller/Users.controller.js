sap.ui.define([
    "sap/m/Button", "sap/m/Dialog", "sap/m/Input", "sap/m/Text", "sap/m/VBox",
    "uim/cve/controller/BaseController", "uim/cve/model/api", "uim/cve/model/dialogs", "uim/cve/model/texts"
], function (Button, Dialog, Input, Text, VBox, BaseController, api, dialogs, texts) {
    "use strict";

    const fields = (isNew) => [
        { name: "username", required: true, readOnly: !isNew },
        { name: "displayName", required: true },
        { name: "email", type: "Email" },
        { name: "role", type: "select", options: dialogs.options("role", ["Viewer", "Analyst", "Manager", "Administrator"]) },
        { name: "language", type: "select", options: [{ key: "", text: texts.get("browserLanguage") }, ...texts.languages] }
    ].concat(isNew ? [] : { name: "active", type: "check" });

    /** Shows a generated password exactly once. */
    function showPassword(issued) {
        const dialog = new Dialog({
            title: texts.get("temporaryPassword", [issued.user.username]),
            content: new VBox({
                items: [
                    new Input({ value: issued.password, editable: false }),
                    new Text({ text: texts.get("temporaryPasswordHint") }).addStyleClass("sapUiTinyMarginTop")
                ]
            }).addStyleClass("sapUiSmallMargin"),
            endButton: new Button({ text: texts.get("close"), press: () => dialog.close() }),
            afterClose: () => dialog.destroy()
        });
        dialog.open();
    }

    return BaseController.extend("uim.cve.controller.Users", {
        onInit: function () { this.attach("users", { items: [], search: "" }); },

        load: async function () { return { items: await api.list("users", { search: this._model.getProperty("/search") }) }; },

        onCreate: async function () {
            const issued = await this.editRecord("users", { role: "Viewer", language: "" }, texts.get("create"), fields(true));
            if (issued) {
                showPassword(issued);
            }
        },

        onEdit: function (event) {
            const user = this.item(event);
            this.editRecord("users", user, user.username, fields(false));
        },

        onReset: async function (event) {
            const user = this.item(event);
            if (!await dialogs.confirm(texts.get("confirmReset", [user.username]), texts.get("resetPassword"))) {
                return;
            }
            try {
                showPassword(await api.post("users/" + user.id + "/password"));
                this.reload();
            } catch (e) {
                dialogs.showError(e);
            }
        },

        onDelete: async function (event) {
            const user = this.item(event);
            if (await this.removeRecord("users", user.id, user.username)) {
                this.reload();
            }
        }
    });
});
