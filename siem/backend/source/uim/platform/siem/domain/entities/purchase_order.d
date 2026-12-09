/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.purchase_order;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Purchase order (single item): what is ordered from which vendor at which price, delivered when and where.
/// Released by a purchasing manager; the received quantity and the receipt states follow the goods receipts.
struct PurchaseOrder {
    enum entitySet = "purchase-orders";
    enum collection = "siem_purchase_orders";
    enum icon = "sap-icon://sales-order";

    mixin EntityKey;
    @Column string orderNumber;                           /// defaults to the key
    @Required @Column @Ref("vendors") string vendorId;
    @Required @Column @Ref("materials") string materialId;
    @Required @Ref("plants") string plantId;
    @Ref("storage-locations") string storageLocationId;  /// default receiving location
    string purchasingOrg;
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @Range(0, 1e12) double netPrice = 0;                 /// per unit; defaults from the info record
    @Code(3) string currency = "EUR";
    @System double netValue = 0;                          /// quantity × net price (system)
    @System double receivedQuantity = 0;                  /// goods receipts minus returns (system)
    @Column @DateValue string deliveryDate;
    @Ref("purchase-requisitions") string requisitionId;
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @LongText string notes;
    @Column PurchaseOrderStatus status = PurchaseOrderStatus.created;
    mixin AuditTrail;
}
