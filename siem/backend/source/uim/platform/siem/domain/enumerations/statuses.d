/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.enumerations.statuses;

@safe:

/// Plant (organizational unit for procurement and inventory). Inactive plants take no new documents.
enum PlantStatus {
    active,
    inactive
}

/// Storage location of a plant. Blocked locations take no goods receipts.
enum StorageLocationStatus {
    active,
    blocked
}

/// Material type (SAP SIEM material types ROH, HALB, FERT, HIBE, HAWA, VERP).
enum MaterialType {
    rawMaterial,
    semiFinished,
    finished,
    consumable,
    tradingGoods,
    packaging
}

/// Material master status. Blocked materials cannot be requested or ordered; discontinued is final.
enum MaterialStatus {
    active,
    blocked,
    discontinued
}

/// Vendor (supplier) master status. Blocked vendors cannot receive purchase orders; archived is final.
enum VendorStatus {
    active,
    blocked,
    archived
}

/// Purchasing info record: the agreed price of a material from a vendor.
enum InfoRecordStatus {
    active,
    expired
}

/// Purchase requisition: open → released (Approve) → converted (into a purchase order) → closed.
enum RequisitionStatus {
    open,
    released,
    converted,
    closed,
    cancelled
}

/// Purchase order: created → released (Approve) → partiallyReceived → received → closed (Approve).
/// The receipt states are set by the system from the posted goods receipts.
enum PurchaseOrderStatus {
    created,
    released,
    partiallyReceived,
    received,
    closed,
    cancelled
}

/// Movement type of a goods movement referencing a purchase order (SAP 101 / 122).
enum MovementType {
    goodsReceipt,
    returnToVendor
}

/// Stock type a goods receipt posts into.
enum StockType {
    unrestricted,
    qualityInspection,
    blocked
}

/// Goods receipt (material document). A reversal requires the Approve scope.
enum GoodsReceiptStatus {
    posted,
    reversed
}

enum Priority {
    low,
    medium,
    high,
    urgent
}
