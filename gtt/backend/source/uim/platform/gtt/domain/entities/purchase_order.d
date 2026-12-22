/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.purchase_order;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Purchase order whose fulfillment is tracked from confirmation to invoice.
struct PurchaseOrder {
    enum entitySet = "purchase-orders";
    enum collection = "gtt_purchase_orders";
    enum icon = "sap-icon://cart";

    mixin EntityKey;
    @Column string orderNumber;                           /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column string supplierId;
    @Ref("locations") string buyerLocationId;
    @Ref("locations") string supplierLocationId;
    @LongText string items;
    @DateValue string orderDate;
    @Column @DateValue string expectedDeliveryDate;
    @DateValue string actualDeliveryDate;
    @Column @Range(0, 1e12) double totalAmount = 0;
    @Column @Code(3) string currency;
    @Column PurchaseOrderStatus status = PurchaseOrderStatus.created;
    mixin TrackingState;
    mixin AuditTrail;
}
