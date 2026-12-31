sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the warehouse (overview.attention.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/bw/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "failedChains", set: "process-chains", filter: "lastRunStatus=failed", icon: "sap-icon://error", type: "Error" },
        { key: "failedLoads", set: "data-transfer-processes", filter: "lastRunStatus=failed", icon: "sap-icon://alert", type: "Error" },
        { key: "expiringAuthorizations", set: "analysis-authorizations", status: "active", icon: "sap-icon://past", type: "Warning" },
        { key: "chainsNeverRun", set: "process-chains", status: "active", filter: "lastRunStatus=never", icon: "sap-icon://pending", type: "Warning" },
        { key: "draftInfoObjects", set: "info-objects", status: "draft", icon: "sap-icon://dimension", type: "Information" },
        { key: "revisedProviders", set: "composite-providers", status: "revised", icon: "sap-icon://combine", type: "Information" },
        { key: "lockedDataSlices", set: "planning-objects", filter: "locked=true", icon: "sap-icon://locked", type: "Information" }
    ];
});
