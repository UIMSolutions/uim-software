/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.specification;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Specification of a product property with target value and tolerance (material, quality, regulatory, ...).
struct Specification {
    enum entitySet = "specifications";
    enum collection = "plm_specifications";
    enum icon = "sap-icon://measure";

    mixin EntityKey;
    @Column string specificationNumber;                   /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column SpecificationType specificationType = SpecificationType.quality;
    @Required string property;                            /// e.g. tensile strength
    string targetValue;
    string lowerLimit;                                    /// numeric, optional
    string upperLimit;                                    /// numeric, optional
    string unit;
    string testMethod;
    @Column string complianceStandard;                    /// e.g. ISO 9001, REACH, RoHS
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
