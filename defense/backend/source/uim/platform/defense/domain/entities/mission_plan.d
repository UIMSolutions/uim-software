/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.mission_plan;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Operation planned and executed from the domestic base.
struct MissionPlan {
    enum entitySet = "missions";
    enum collection = "defense_missions";
    enum icon = "sap-icon://flag";

    mixin EntityKey;
    @Required @Column string reference;
    @Required @Column string name;
    @LongText string objective;
    @Column string missionType;
    @Column string region;
    @Column MissionStatus status = MissionStatus.planned;
    @DateValue string plannedStart;
    @DateValue string plannedEnd;
    string assignedContingentIds;
    string locationId;
    string downstreamProcessState;
    mixin AuditTrail;
}
