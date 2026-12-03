/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.physical_inventory;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Physical inventory document of a storage bin (and product). Posting the count sets the book stock to the
/// counted quantity; differences need a reason and the Approve scope.
struct PhysicalInventory {
    enum entitySet = "physical-inventories";
    enum collection = "ewm_physical_inventories";
    enum icon = "sap-icon://checklist-item";

    mixin EntityKey;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Required @Column @Ref("storage-bins") string storageBinId;
    @Required @Column @Ref("products") string productId;
    string batch;
    @System @Range(0, 1e12) double bookQuantity = 0;   /// snapshot of the book stock when the document is created
    @Column @Range(0, 1e12) double countedQuantity = 0;
    string unit = "EA";
    @Column @DateValue string plannedDate;
    string counter;
    string differenceReason;
    @Column CountStatus status = CountStatus.planned;
    UserId countedBy;
    @DateTimeValue string countedAt;
    UserId postedBy;
    @DateTimeValue string postedAt;
    mixin AuditTrail;
}
