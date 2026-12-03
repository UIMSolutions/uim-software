/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.planning_area;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Planning model shared by all plans of an area: time bucket, units, currency and planning horizon
/// (SAP IBP planning area / planning level).
struct PlanningArea {
    enum entitySet = "planning-areas";
    enum collection = "ibp_planning_areas";
    enum icon = "sap-icon://map-2";

    mixin EntityKey;
    @Required @Column string code;
    @Required @Column string name;
    @LongText string description;
    @Column PlanningAreaStatus status = PlanningAreaStatus.draft;
    @Column TimeBucket timeBucket = TimeBucket.month;
    @Column string owner;
    @Required string baseUnit = "EA";
    @Code(3) string currency = "EUR";
    @DateValue string horizonStart;
    @Column @DateValue string horizonEnd;
    mixin AuditTrail;
}
