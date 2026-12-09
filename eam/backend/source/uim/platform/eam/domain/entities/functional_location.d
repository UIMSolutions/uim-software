/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.functional_location;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Functional location: a place in the technical structure where equipment is installed
/// (plant → building → line → station). Locations form a hierarchy through their parent.
struct FunctionalLocation {
    enum entitySet = "functional-locations";
    enum collection = "eam_functional_locations";
    enum icon = "sap-icon://functional-location";

    mixin EntityKey;
    @Required @Column string locationLabel;               /// structure indicator, e.g. "HH-01-L2-ST04"
    @Required @Column string name;
    @LongText string description;
    @Column FunctionalLocationType locationType = FunctionalLocationType.plant;
    @Column @Ref("functional-locations") string parentLocationId;
    string plantSection;
    string costCenter;
    string address;
    @Column FunctionalLocationStatus status = FunctionalLocationStatus.active;
    mixin AuditTrail;
}
