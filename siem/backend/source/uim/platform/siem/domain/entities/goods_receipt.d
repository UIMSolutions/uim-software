/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.goods_receipt;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Goods receipt (material document) for a purchase order: posts the quantity into the stock of a storage
/// location and updates the received quantity of the order. Posted documents are only reversed, never changed.
struct GoodsReceipt {
    enum entitySet = "goods-receipts";
    enum collection = "siem_goods_receipts";
    enum icon = "sap-icon://shipping-status";

    mixin EntityKey;
    @Column string documentNumber;                        /// defaults to the key
    @Required @Column @Ref("purchase-orders") string purchaseOrderId;
    @Column @Ref("materials") string materialId;          /// from the purchase order (system)
    @Ref("plants") string plantId;                        /// from the purchase order (system)
    @Column @Ref("storage-locations") string storageLocationId;   /// defaults to the receiving location of the order
    @Column MovementType movementType = MovementType.goodsReceipt;
    StockType stockType = StockType.unrestricted;
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @DateValue string postingDate;                        /// defaults to today
    @DateValue string documentDate;
    string deliveryNote;
    @System UserId postedBy;
    @System @DateTimeValue string postedAt;
    string reversalReason;
    @Column GoodsReceiptStatus status = GoodsReceiptStatus.posted;
    mixin AuditTrail;
}
