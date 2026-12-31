sap.ui.define([], function () {
    "use strict";

    /**
     * "Needs attention" items of the control tower (overview.alerts.<key>), most severe first.
     * Mirrors the backend attentionCatalog (GET /api/v1/gtt/notifications returns the same keys with counts).
     * `set` / `status` / `filter` describe the list report an item opens; `type` is the Fiori 3 message type.
     */
    return [
        { key: "shipmentExceptions", set: "shipments", status: "exception", icon: "sap-icon://alert", type: "Error" },
        { key: "deliveryExceptions", set: "deliveries", status: "exception", icon: "sap-icon://alert", type: "Error" },
        { key: "processExceptions", set: "tracked-processes", status: "exception", icon: "sap-icon://process", type: "Error" },
        { key: "overdueShipments", set: "shipments", filter: "overdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "overdueDeliveries", set: "deliveries", filter: "overdue=true", icon: "sap-icon://lateness", type: "Warning" },
        { key: "overduePurchaseOrders", set: "purchase-orders", filter: "overdue=true", icon: "sap-icon://cart", type: "Warning" },
        { key: "overdueSalesOrders", set: "sales-orders", filter: "overdue=true", icon: "sap-icon://sales-order", type: "Warning" },
        { key: "unmatchedEvents", set: "tracking-events", status: "error", icon: "sap-icon://chain-link", type: "Warning" },
        { key: "draftModels", set: "tracking-models", status: "draft", icon: "sap-icon://org-chart", type: "Information" }
    ];
});
