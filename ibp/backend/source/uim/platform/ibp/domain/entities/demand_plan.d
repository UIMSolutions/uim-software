/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.demand_plan;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Demand plan of a product and location for a period: statistical forecast, sales input and the
/// consensus quantity agreed in the demand review.
struct DemandPlan {
    enum entitySet = "demand-plans";
    enum collection = "ibp_demand_plans";
    enum icon = "sap-icon://trend-up";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("planning-areas") string planningAreaId;
    @Column @Ref("sop-cycles") string sopCycleId;
    @Required @Column string productId;
    @Column string location;
    string customerRegion;
    @DateValue string periodStart;
    @Column @DateValue string periodEnd;
    @Range(0, 1e12) double statisticalForecast = 0;
    @Range(0, 1e12) double salesForecast = 0;
    @Column @Range(0, 1e12) double consensusQuantity = 0;
    string unit = "EA";
    @Range(0, 100) double forecastAccuracy = 0;    /// percent (100 - MAPE) of the last closed periods
    @Column PlanStatus status = PlanStatus.draft;
    @Column string planner;
    UserId approvedBy;
    @DateTimeValue string approvedAt;
    mixin AuditTrail;
}
