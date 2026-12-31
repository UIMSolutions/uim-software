sap.ui.define([
    "uim/cve/controller/FindingsBase", "uim/cve/model/api", "uim/cve/model/records", "uim/cve/model/texts"
], function (FindingsBase, api, records, texts) {
    "use strict";

    return FindingsBase.extend("uim.cve.controller.Findings", {
        onInit: function () {
            this.attach("findings", { findings: [], search: "", status: "active", options: ["", "active", ...records.FINDING_STATUS].map((c) => ({ key: c })) });
        },

        onRoute: function (args) {
            const query = args["?query"];
            if (query) {
                this._model.setProperty("/search", query.search || "");
                this._model.setProperty("/status", query.status || "");
            }
        },

        optionText: function (key) {
            if (!key) {
                return texts.get("all");
            }
            return key === "active" ? texts.get("filterActive") : texts.code("findingStatus", key);
        },

        load: async function () {
            const { search, status } = this._model.getData();
            return { findings: await api.list("findings", { search: search, status: status }) };
        },

        onOpen: function (event) { this.router().navTo("vulnerability", { id: this.item(event).vulnerabilityId }); }
    });
});
