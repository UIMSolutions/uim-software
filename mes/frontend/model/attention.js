sap.ui.define([], function () {
    "use strict";

    /**
     * Exception items of the warehouse monitor (overview.alerts.<key>), most severe first.
     * Shared by the launchpad ("Needs Attention") and the notification bell of the shell bar.
     * `set` / `status` name the list report the item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "overdueOutbound", set: "outbound-deliveries", icon: "sap-icon://shipping-status", type: "Error" },
        { key: "overdueInbound", set: "inbound-deliveries", icon: "sap-icon://inbox", type: "Error" },
        { key: "expiringStock", set: "stock-items", icon: "sap-icon://lateness", type: "Error" },
        { key: "resourcesUnavailable", set: "resources", status: "maintenance", icon: "sap-icon://machine", type: "Warning" },
        { key: "blockedBins", set: "storage-bins", icon: "sap-icon://locked", type: "Warning" },
        { key: "restrictedStock", set: "stock-items", status: "qualityInspection", icon: "sap-icon://inspection", type: "Warning" },
        { key: "countsToPost", set: "physical-inventories", status: "counted", icon: "sap-icon://checklist-item", type: "Warning" },
        { key: "openTasks", set: "warehouse-tasks", status: "open", icon: "sap-icon://task", type: "Information" }
    ];
});
