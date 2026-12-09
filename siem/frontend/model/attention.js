sap.ui.define([], function () {
    "use strict";

    /**
     * Exceptions of the procurement and inventory monitor (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/siem/notifications returns the same keys with counts).
     * `set` / `status` name the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "overdueDeliveries", set: "purchase-orders", icon: "sap-icon://lateness", type: "Error" },
        { key: "belowReorderPoint", set: "materials", icon: "sap-icon://alert", type: "Error" },
        { key: "ordersToRelease", set: "purchase-orders", status: "created", icon: "sap-icon://approvals", type: "Warning" },
        { key: "requisitionsToRelease", set: "purchase-requisitions", status: "open", icon: "sap-icon://request", type: "Warning" },
        { key: "requisitionsToConvert", set: "purchase-requisitions", status: "released", icon: "sap-icon://sales-order", type: "Warning" },
        { key: "stockInQualityInspection", set: "stock-items", icon: "sap-icon://inspection", type: "Warning" },
        { key: "blockedStock", set: "stock-items", icon: "sap-icon://locked", type: "Warning" },
        { key: "expiredInfoRecords", set: "purchasing-info-records", status: "active", icon: "sap-icon://past", type: "Warning" },
        { key: "blockedVendors", set: "vendors", status: "blocked", icon: "sap-icon://supplier", type: "Information" }
    ];
});
