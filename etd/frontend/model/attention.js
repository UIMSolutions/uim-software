sap.ui.define([], function () {
    "use strict";

    /**
     * Attention items of the overview (overview.attention.<key>), most severe first, with the list report they
     * open. Shared by the launchpad ("Needs attention") and the shell notifications.
     */
    return [
        { key: "criticalIncidents", set: "incidents", search: "critical", type: "Error", icon: "sap-icon://shield" },
        { key: "criticalAlerts", set: "alerts", status: "open", type: "Error", icon: "sap-icon://alert" },
        { key: "unassignedAlerts", set: "alerts", status: "open", type: "Warning", icon: "sap-icon://employee-lookup" },
        { key: "silentSources", set: "log-sources", status: "silent", type: "Warning", icon: "sap-icon://disconnected" },
        { key: "expiredIndicators", set: "threat-indicators", status: "active", type: "Warning", icon: "sap-icon://history" }
    ];
});
