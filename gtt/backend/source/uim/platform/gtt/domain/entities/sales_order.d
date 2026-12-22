/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.sales_order;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Sales order whose fulfillment is tracked from acceptance to delivery at the customer.
struct SalesOrder {
    enum entitySet = "sales-orders";
    enum collection = "gtt_sales_orders";
    enum icon = "sap-icon://sales-order";

    mixin EntityKey;
    @Column string orderNumber;                           /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column string customerId;
    @Ref("locations") string sellerLocationId;
    @Ref("locations") string customerLocationId;
    @LongText string items;
    @DateValue string orderDate;
    @Column @DateValue string requestedDeliveryDate;
    @DateValue string actualDeliveryDate;
    @Column @Range(0, 1e12) double totalAmount = 0;
    @Column @Code(3) string currency;
    @Column SalesOrderStatus status = SalesOrderStatus.accepted;
    mixin TrackingState;
    mixin AuditTrail;
}
