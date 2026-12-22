/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.delivery;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Inbound delivery (ASN) or outbound delivery, usually transported by a shipment. When all deliveries of an
/// order have arrived, the order is fulfilled.
struct Delivery {
    enum entitySet = "deliveries";
    enum collection = "gtt_deliveries";
    enum icon = "sap-icon://supplier";

    mixin EntityKey;
    @Column string deliveryNumber;                        /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column DeliveryType deliveryType = DeliveryType.outbound;
    @Column @Ref("shipments") string shipmentId;
    @Ref("purchase-orders") string purchaseOrderId;
    @Ref("sales-orders") string salesOrderId;
    @Ref("locations") string originLocationId;
    @Column @Ref("locations") string destinationLocationId;
    string carrierReference;
    @LongText string items;
    @Column @DateValue string plannedDate;
    @DateValue string actualDate;
    string proofOfDelivery;                               /// document reference
    @Column DeliveryStatus status = DeliveryStatus.created;
    mixin TrackingState;
    mixin AuditTrail;
}
