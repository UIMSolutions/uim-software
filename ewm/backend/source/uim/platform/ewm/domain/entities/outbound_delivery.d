/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.outbound_delivery;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Outbound delivery order of a customer. Starting picking creates the picking tasks (FIFO stock removal);
/// goods issue requires a passed goods issue gate and the Approve scope.
struct OutboundDelivery {
    enum entitySet = "outbound-deliveries";
    enum collection = "ewm_outbound_deliveries";
    enum icon = "sap-icon://shipping-status";

    mixin EntityKey;
    @Required @Column string deliveryNumber;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column string customer;
    string salesOrder;
    @Column @Ref("products") string productId;
    @Range(0, 1e12) double requestedQuantity = 0;
    @Column @Range(0, 1e12) double pickedQuantity = 0;
    string unit = "EA";
    @Column @DateValue string plannedGoodsIssueDate;
    string route;
    @Ref("storage-bins") string stagingBinId;      /// goods issue staging area / door
    Priority priority = Priority.medium;
    @Column OutboundStatus status = OutboundStatus.created;
    UserId goodsIssueBy;
    @DateTimeValue string goodsIssueAt;
    mixin AuditTrail;
}
