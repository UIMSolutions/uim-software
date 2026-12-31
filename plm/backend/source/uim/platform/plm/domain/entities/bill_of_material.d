/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.bill_of_material;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Bill of material of a product: its components with quantities, per usage (engineering, manufacturing, ...).
/// Components are "<product key>:<quantity>" entries, e.g. "PRD-1002:2, PRD-1003:0.5".
struct BillOfMaterial {
    enum entitySet = "boms";
    enum collection = "plm_boms";
    enum icon = "sap-icon://tree";

    mixin EntityKey;
    @Column string bomNumber;                             /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column BomType bomType = BomType.engineering;
    string plant;
    @Range(0, 1_000_000_000) double baseQuantity = 1;
    string baseUnit = "PC";
    @LongText string components;
    @System long componentCount;                          /// number of component lines (system)
    @DateValue string validFrom;
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
