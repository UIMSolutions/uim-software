/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.exercise;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Training exercise, optionally linked to a mission plan.
struct Exercise {
    enum entitySet = "exercises";
    enum collection = "defense_exercises";
    enum icon = "sap-icon://physical-activity";

    mixin EntityKey;
    @Required @Column string reference;
    @Required @Column string name;
    @Column string exerciseType;
    string exerciseScope;
    @Column ExerciseStatus status = ExerciseStatus.planned;
    @Ref("missions") string missionPlanId;
    @Column @DateValue string plannedStart;
    @DateValue string plannedEnd;
    string contingencyLevel;
    bool relocationRequired;
    string locationId;
    mixin AuditTrail;
}
