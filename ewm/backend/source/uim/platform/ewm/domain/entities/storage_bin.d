/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.storage_bin;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Storage bin: the smallest addressable location (storage type → section → aisle / stack / level).
/// maxQuantity limits the stock of the bin (0 = unlimited); blocking indicators stop putaway or removal.
struct StorageBin {
    enum entitySet = "storage-bins";
    enum collection = "ewm_storage_bins";
    enum icon = "sap-icon://grid";

    mixin EntityKey;
    @Required @Column string binCode;              /// unique per warehouse, e.g. 0010-01-02-A
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column string storageType;                    /// e.g. 0010 high rack, 0020 bulk, 9010 GR zone
    string storageSection;
    string aisle;
    string stack;
    string level;
    @Column BinCategory category = BinCategory.rack;
    @Range(0, 1e9) double maxQuantity = 0;
    @Range(0, 1e7) double maxWeightKg = 0;
    @Column BinStatus status = BinStatus.available;
    string blockReason;
    @DateValue string lastCountDate;
    mixin AuditTrail;
}
