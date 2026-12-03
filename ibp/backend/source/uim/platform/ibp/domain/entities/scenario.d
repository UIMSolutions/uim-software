/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.scenario;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// What-if scenario on top of a planning area: demand and supply changes with their impact.
/// Adopting a scenario makes it the plan of record and requires the Approve scope.
struct Scenario {
    enum entitySet = "scenarios";
    enum collection = "ibp_scenarios";
    enum icon = "sap-icon://simulate";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("planning-areas") string planningAreaId;
    @Ref("demand-plans") string baseDemandPlanId;
    @LongText string assumptions;
    @Column @Range(-100, 500) double demandChangePercent = 0;
    @Range(-100, 500) double supplyChangePercent = 0;
    @Column @Range(-1e12, 1e12) double revenueImpact = 0;
    @Code(3) string currency = "EUR";
    @Range(0, 100) double projectedServiceLevel = 0;
    @Column ScenarioStatus status = ScenarioStatus.draft;
    @Column string owner;
    @DateTimeValue string simulatedAt;
    UserId adoptedBy;
    mixin AuditTrail;
}
