sap.ui.define([], function () {
    "use strict";

    /**
     * Exceptions of the maintenance monitor (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/eam/notifications returns the same keys with counts).
     * `set` / `status` name the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "openBreakdowns", set: "maintenance-notifications", icon: "sap-icon://alert", type: "Error" },
        { key: "overdueOrders", set: "maintenance-orders", icon: "sap-icon://lateness", type: "Error" },
        { key: "urgentNotifications", set: "maintenance-notifications", status: "outstanding", icon: "sap-icon://message-warning", type: "Warning" },
        { key: "ordersToRelease", set: "maintenance-orders", status: "created", icon: "sap-icon://approvals", type: "Warning" },
        { key: "ordersToClose", set: "maintenance-orders", status: "completed", icon: "sap-icon://complete", type: "Warning" },
        { key: "plansDue", set: "maintenance-plans", status: "active", icon: "sap-icon://appointment-2", type: "Warning" },
        { key: "warrantyExpiring", set: "equipment", icon: "sap-icon://past", type: "Warning" },
        { key: "equipmentInMaintenance", set: "equipment", status: "inMaintenance", icon: "sap-icon://machine", type: "Information" }
    ];
});
