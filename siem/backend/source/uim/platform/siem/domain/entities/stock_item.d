/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.stock_item;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Stock of a material in a storage location by stock type. Maintained by goods receipts; manual changes
/// are inventory adjustments (physical inventory differences, transfers between stock types).
struct StockItem {
    enum entitySet = "stock-items";
    enum collection = "siem_stock_items";
    enum icon = "sap-icon://inventory";

    mixin EntityKey;
    @Required @Column @Ref("materials") string materialId;
    @Required @Column @Ref("plants") string plantId;
    @Required @Column @Ref("storage-locations") string storageLocationId;
    @Column @Range(0, 1e12) double unrestrictedQuantity = 0;
    @Column @Range(0, 1e12) double qualityInspectionQuantity = 0;
    @Column @Range(0, 1e12) double blockedQuantity = 0;
    string unit = "EA";
    @System @DateTimeValue string lastMovementAt;
    mixin AuditTrail;
}
