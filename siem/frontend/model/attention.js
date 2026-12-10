sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the security operations center (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/siem/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "criticalAlerts", set: "alerts", filter: "severity=critical", icon: "sap-icon://alert", type: "Error" },
        { key: "slaBreachedIncidents", set: "incidents", filter: "slaBreached=true", icon: "sap-icon://lateness", type: "Error" },
        { key: "unassignedAlerts", set: "alerts", status: "open", icon: "sap-icon://employee-rejections", type: "Warning" },
        { key: "highAlerts", set: "alerts", filter: "severity=high", icon: "sap-icon://warning", type: "Warning" },
        { key: "activeIncidents", set: "incidents", status: "investigating", icon: "sap-icon://shield", type: "Warning" },
        { key: "rulesInTesting", set: "correlation-rules", status: "testing", icon: "sap-icon://lab", type: "Information" },
        { key: "expiringIndicators", set: "threat-indicators", status: "active", icon: "sap-icon://past", type: "Information" }
    ];
});
