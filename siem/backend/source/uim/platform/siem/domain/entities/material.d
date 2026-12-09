/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.material;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Material master (purchasing and inventory view): what is procured, stocked and valuated.
struct Material {
    enum entitySet = "materials";
    enum collection = "siem_materials";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Required @Column string materialNumber;
    @Required @Column string name;
    @Column MaterialType materialType = MaterialType.rawMaterial;
    @Column string materialGroup;
    @Required @Column string baseUnit = "EA";
    string valuationClass;
    @Range(0, 1e12) double standardPrice = 0;      /// price per base unit
    @Code(3) string currency = "EUR";
    @Range(0, 1e12) double reorderPoint = 0;       /// reorder when the unrestricted stock falls below
    @Range(0, 1e12) double safetyStock = 0;
    @LongText string description;
    @Column MaterialStatus status = MaterialStatus.active;
    mixin AuditTrail;
}
