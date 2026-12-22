sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the engineering cockpit (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/asset-strategy-performance/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "blockedProducts", set: "products", status: "blocked", icon: "sap-icon://locked", type: "Error" },
        { key: "criticalChanges", set: "change-requests", status: "submitted", filter: "priority=critical", icon: "sap-icon://alert", type: "Error" },
        { key: "qualityIssues", set: "collaborations", filter: "collaborationType=qualityIssue", icon: "sap-icon://quality-issue", type: "Error" },
        { key: "overdueChanges", set: "change-requests", filter: "overdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "overdueCollaborations", set: "collaborations", filter: "overdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "submittedChanges", set: "change-requests", status: "submitted", icon: "sap-icon://paper-plane", type: "Warning" },
        { key: "approvedChanges", set: "change-requests", status: "approved", icon: "sap-icon://accept", type: "Information" },
        { key: "bomsInReview", set: "boms", status: "inReview", icon: "sap-icon://tree", type: "Information" },
        { key: "documentsInReview", set: "documents", status: "inReview", icon: "sap-icon://documents", type: "Information" },
        { key: "productsInReview", set: "products", status: "inReview", icon: "sap-icon://product", type: "Information" }
    ];
});
