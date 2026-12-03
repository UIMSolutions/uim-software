/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.supply_plan;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Supply plan that covers a demand plan from a location (plant, supplier or transfer lane),
/// with planned quantity and the available capacity of the period.
struct SupplyPlan {
    enum entitySet = "supply-plans";
    enum collection = "ibp_supply_plans";
    enum icon = "sap-icon://supplier";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Ref("planning-areas") string planningAreaId;
    @Required @Column @Ref("demand-plans") string demandPlanId;
    @Required @Column string productId;
    @Required @Column string location;
    @Column SupplyType supplyType = SupplyType.production;
    @DateValue string periodStart;
    @DateValue string periodEnd;
    @Column @Range(0, 1e12) double plannedQuantity = 0;
    @Range(0, 1e12) double availableCapacity = 0;  /// 0 = unconstrained
    string unit = "EA";
    @Column PlanStatus status = PlanStatus.draft;
    string planner;
    UserId approvedBy;
    @DateTimeValue string approvedAt;
    mixin AuditTrail;
}
