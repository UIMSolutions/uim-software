/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.readiness_profile;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Readiness snapshot of a contingent for a mission.
struct ReadinessProfile {
    enum entitySet = "readiness";
    enum collection = "defense_readiness";
    enum icon = "sap-icon://status-positive";

    mixin EntityKey;
    @Required @Column @Ref("contingents") string contingentId;
    @Ref("missions") string missionPlanId;
    @Column @Range(0, 100) long personnelReadyPercent;
    @Column @Range(0, 100) long equipmentReadyPercent;
    @Column @Range(0, 100) long supplyReadyPercent;
    @Range(0, 100_000) long maintenanceOpenCount;
    string mobilityState;
    string communicationState;
    @Column ReadinessStatus status = ReadinessStatus.medium;
    mixin AuditTrail;
}
