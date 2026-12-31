sap.ui.define([
    "uim/cve/controller/BaseController", "uim/cve/model/api", "uim/cve/model/records", "uim/cve/model/texts"
], function (BaseController, api, records, texts) {
    "use strict";

    return BaseController.extend("uim.cve.controller.Assets", {
        onInit: function () { this.attach("assets", { items: [], search: "" }); },

        load: async function () { return { items: await api.list("assets", { search: this._model.getProperty("/search") }) }; },

        onCreate: function () {
            this.editRecord("assets", { criticality: "medium" }, texts.get("create"), records.asset());
        },
        onEdit: function (event) {
            const asset = this.item(event);
            this.editRecord("assets", asset, asset.name, records.asset());
        },
        onDelete: async function (event) {
            const asset = this.item(event);
            if (await this.removeRecord("assets", asset.id, asset.name)) {
                this.reload();
            }
        }
    });
});
