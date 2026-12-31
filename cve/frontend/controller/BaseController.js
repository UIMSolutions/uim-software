sap.ui.define([
    "sap/ui/core/mvc/Controller",
    "sap/ui/model/json/JSONModel",
    "uim/cve/model/api",
    "uim/cve/model/dialogs",
    "uim/cve/model/formatter",
    "uim/cve/model/texts"
], function (Controller, JSONModel, api, dialogs, formatter, texts) {
    "use strict";

    /** Common parts of all pages: loading data into the default model, navigation, deleting. */
    return Controller.extend("uim.cve.controller.BaseController", {
        formatter: formatter,

        /** Loads the page whenever its route matches. */
        attach: function (route, initial) {
            this._model = new JSONModel(initial);
            this._model.setSizeLimit(100000);
            this.getView().setModel(this._model);
            this.router().getRoute(route).attachPatternMatched((event) => {
                this.onRoute(event.getParameter("arguments"));
                this.reload();
            });
        },

        router: function () { return this.getOwnerComponent().getRouter(); },
        onRoute: function () {},

        /** Runs load() of the page. An answer that a newer request has overtaken is dropped. */
        reload: async function () {
            const run = this._run = (this._run || 0) + 1;
            this.getView().setBusy(true);
            try {
                const data = await this.load();
                if (run === this._run) {
                    this._model.setData(data, true);
                    this._model.refresh(true);
                }
            } catch (e) {
                if (e.status !== 401) {
                    dialogs.showError(e);
                }
            } finally {
                if (run === this._run) {
                    this.getView().setBusy(false);
                }
            }
        },

        item: (event) => event.getSource().getBindingContext().getObject(),

        /** Asks, deletes and reports; true when the record is gone. */
        removeRecord: async function (set, id, name) {
            if (!await dialogs.confirm(texts.get("confirmDelete", [name]), texts.get("delete"))) {
                return false;
            }
            try {
                await api.remove(set + "/" + id);
                dialogs.toast("deleted");
                return true;
            } catch (e) {
                dialogs.showError(e);
                return false;
            }
        },

        /** Creates or changes a record in a dialog and reloads the page. */
        editRecord: async function (set, record, title, fields, hint) {
            const saved = await dialogs.form({
                title: title, fields: fields, data: record, hint: hint,
                save: (values) => record.id
                    ? api.patch(set + "/" + record.id, Object.assign(values, { version: record.version }))
                    : api.post(set, values)
            });
            if (saved) {
                dialogs.toast("saved");
                this.reload();
            }
            return saved;
        }
    });
});
