sap.ui.define([
    "uim/cve/controller/BaseController", "uim/cve/model/records"
], function (BaseController, records) {
    "use strict";

    /** Editing findings, shared by the list of findings and the page of a vulnerability. */
    return BaseController.extend("uim.cve.controller.FindingsBase", {
        onEditFinding: function (event) {
            const finding = this.item(event);
            this.editRecord("findings", finding, finding.cveId + " · " + finding.assetName,
                [records.findingStatus(this._canApprove()), ...records.findingDetails()]);
        },

        onDeleteFinding: async function (event) {
            const finding = this.item(event);
            if (await this.removeRecord("findings", finding.id, finding.cveId + " · " + finding.assetName)) {
                this.reload();
            }
        },

        /** Mirrors the backend: a decision can be changed only by those who may take it. */
        canChange: (status, canEdit, canApprove) => canEdit && (canApprove || !records.DECISIONS.includes(status)),

        _canApprove: function () { return this.getOwnerComponent().getModel("session").getProperty("/canApprove"); }
    });
});
