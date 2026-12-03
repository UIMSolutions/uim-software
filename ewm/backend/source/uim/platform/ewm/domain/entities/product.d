/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.product;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Warehouse product: logistics master data of a material (unit, weight, batch and shelf-life handling,
/// preferred putaway storage type).
struct Product {
    enum entitySet = "products";
    enum collection = "ewm_products";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Required @Column string productNumber;
    @Required @Column string name;
    @Column string productGroup;
    @Required string baseUnit = "EA";
    @Range(0, 1e6) double grossWeightKg = 0;
    bool batchManaged;
    bool hazardous;
    @Range(0, 36_500) long shelfLifeDays = 0;
    @Column string putawayStorageType;             /// putaway strategy: preferred storage type
    @Column ProductStatus status = ProductStatus.active;
    mixin AuditTrail;
}
