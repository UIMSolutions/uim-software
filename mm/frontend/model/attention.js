sap.ui.define([], function () {
    "use strict";

    /**
     * Exception items of the shop floor monitor (overview.alerts.<key>), most severe first.
     * Shared by the launchpad ("Needs Attention") and the notification bell of the shell bar.
     * `set` / `status` name the list report the item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "overdueOrders", set: "production-orders", icon: "sap-icon://lateness", type: "Error" },
        { key: "openNonconformances", set: "nonconformances", status: "open", icon: "sap-icon://quality-issue", type: "Error" },
        { key: "openDowntimes", set: "downtime-events", status: "open", icon: "sap-icon://stop", type: "Error" },
        { key: "workCentersUnavailable", set: "work-centers", status: "maintenance", icon: "sap-icon://factory", type: "Warning" },
        { key: "ordersOnHold", set: "production-orders", status: "onHold", icon: "sap-icon://media-pause", type: "Warning" },
        { key: "inspectionsToDecide", set: "quality-inspections", status: "recorded", icon: "sap-icon://inspection", type: "Warning" },
        { key: "batchesOnHold", set: "batches", status: "qualityHold", icon: "sap-icon://tag", type: "Warning" },
        { key: "activeOperations", set: "operations", status: "active", icon: "sap-icon://process", type: "Information" }
    ];
});
