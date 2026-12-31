sap.ui.define([
    "uim/cve/controller/BaseController", "uim/cve/model/api", "uim/cve/model/records", "uim/cve/model/texts"
], function (BaseController, api, records, texts) {
    "use strict";

    return BaseController.extend("uim.cve.controller.Vulnerabilities", {
        onInit: function () {
            this.attach("vulnerabilities", { items: [], search: "", severity: "", severities: ["", ...records.SEVERITIES].map((c) => ({ key: c })) });
        },

        optionText: (key) => key ? texts.code("severity", key) : texts.get("all"),

        load: async function () {
            const { search, severity } = this._model.getData();
            return { items: await api.list("vulnerabilities", { search: search, severity: severity }) };
        },

        onOpen: function (event) { this.router().navTo("vulnerability", { id: this.item(event).id }); },

        onCreate: async function () {
            const saved = await this.editRecord("vulnerabilities", { status: "new" }, texts.get("create"), records.vulnerability());
            if (saved) {
                this.router().navTo("vulnerability", { id: saved.id });
            }
        }
    });
});
