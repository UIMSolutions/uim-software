sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the project cockpit (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/ps/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "budgetExceeded", set: "projects", filter: "budgetHealth=exceeded", icon: "sap-icon://money-bills", type: "Error" },
        { key: "overdueProjects", set: "projects", filter: "overdue=true", icon: "sap-icon://project-definition-triangle-2", type: "Error" },
        { key: "overdueMilestones", set: "milestones", filter: "overdue=true", icon: "sap-icon://flag", type: "Warning" },
        { key: "overdueActivities", set: "network-activities", filter: "overdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "budgetCritical", set: "projects", filter: "budgetHealth=warning", icon: "sap-icon://wallet", type: "Warning" },
        { key: "projectsToRelease", set: "projects", status: "created", icon: "sap-icon://accept", type: "Information" },
        { key: "budgetsToApprove", set: "budgets", status: "planned", icon: "sap-icon://wallet", type: "Information" },
        { key: "budgetsToRelease", set: "budgets", status: "approved", icon: "sap-icon://wallet", type: "Information" }
    ];
});
