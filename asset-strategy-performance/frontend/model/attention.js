sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the asset performance cockpit (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/asset-strategy-performance/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "criticalIndicators", set: "indicators", status: "critical", icon: "sap-icon://alert", type: "Error" },
        { key: "newCriticalRisks", set: "failure-modes", status: "identified", filter: "riskLevel=critical", icon: "sap-icon://quality-issue", type: "Error" },
        { key: "criticalCondition", set: "equipment", filter: "conditionStatus=critical", icon: "sap-icon://machine", type: "Error" },
        { key: "overdueMaintenance", set: "equipment", filter: "maintenanceOverdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "overdueMitigations", set: "failure-modes", filter: "overdue=true", icon: "sap-icon://pending", type: "Warning" },
        { key: "overdueReviews", set: "assessments", filter: "overdue=true", icon: "sap-icon://inspection", type: "Warning" },
        { key: "warningIndicators", set: "indicators", status: "warning", icon: "sap-icon://line-chart", type: "Warning" },
        { key: "pendingAssessments", set: "assessments", status: "completed", icon: "sap-icon://accept", type: "Information" },
        { key: "instructionsInReview", set: "instructions", status: "inReview", icon: "sap-icon://wrench", type: "Information" },
        { key: "unassessedEquipment", set: "equipment", filter: "criticality=unassessed", icon: "sap-icon://machine", type: "Information" }
    ];
});
