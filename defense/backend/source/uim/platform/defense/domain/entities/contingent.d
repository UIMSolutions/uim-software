/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.contingent;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Unit, detachment or deployed team.
struct Contingent {
    enum entitySet = "contingents";
    enum collection = "defense_contingents";
    enum icon = "sap-icon://group";

    mixin EntityKey;
    @Required @Column string code;
    @Required @Column string name;
    @Column string unitType;
    @Column @Range(0, 1_000_000) long personnelStrength;
    @Range(0, 1_000_000) long equipmentCount;
    @Column ContingentStatus status = ContingentStatus.available;
    @Column ReadinessStatus readinessStatus = ReadinessStatus.medium;
    string currentLocationId;
    string destinationLocationId;
    TransportMode transportMode = TransportMode.road;
    mixin AuditTrail;
}
