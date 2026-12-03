/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.inbound_delivery;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Inbound delivery (advanced shipping notification of a supplier). Posting the goods receipt
/// creates the putaway tasks; confirming all of them completes the delivery.
struct InboundDelivery {
    enum entitySet = "inbound-deliveries";
    enum collection = "ewm_inbound_deliveries";
    enum icon = "sap-icon://inbox";

    mixin EntityKey;
    @Required @Column string deliveryNumber;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column string supplier;
    string purchaseOrder;
    @Column @Ref("products") string productId;
    string batch;
    @Range(0, 1e12) double expectedQuantity = 0;
    @Column @Range(0, 1e12) double receivedQuantity = 0;
    string unit = "EA";
    @Column @DateValue string expectedDate;
    @Ref("storage-bins") string doorBinId;         /// door / staging bin the goods are unloaded to
    string carrier;
    @Column InboundStatus status = InboundStatus.planned;
    UserId goodsReceiptBy;
    @DateTimeValue string goodsReceiptAt;
    mixin AuditTrail;
}
