/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.storage_location;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Storage location of a plant: where stock is kept and goods receipts are posted to.
struct StorageLocation {
    enum entitySet = "storage-locations";
    enum collection = "siem_storage_locations";
    enum icon = "sap-icon://building";

    mixin EntityKey;
    @Required @Column string storageLocationCode;    /// unique per plant
    @Required @Column string name;
    @Required @Column @Ref("plants") string plantId;
    @LongText string description;
    @Column StorageLocationStatus status = StorageLocationStatus.active;
    mixin AuditTrail;
}
