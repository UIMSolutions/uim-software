/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.maintenance_plan;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Preventive maintenance plan: a cycle (every n days / weeks / months / years or counter units) after which
/// the plan's maintenance items become due. Scheduling creates one preventive order per active item.
struct MaintenancePlan {
    enum entitySet = "maintenance-plans";
    enum collection = "eam_maintenance_plans";
    enum icon = "sap-icon://appointment-2";

    mixin EntityKey;
    @Column string planNumber;                            /// defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column PlanCategory category = PlanCategory.timeBased;
    @Column @Range(1, 100_000) long cycleLength = 1;
    @Column CycleUnit cycleUnit = CycleUnit.months;
    @Range(0, 365) long leadTimeDays = 14;                /// call horizon: orders are due this many days ahead
    @DateValue string startDate;                          /// first due date; defaults to today
    @Column @DateValue string nextDueDate;                /// defaults to the start date; advanced by scheduling
    @System @DateValue string lastCallDate;               /// due date of the last scheduling run (system)
    @System long callCount;                               /// number of scheduling runs (system)
    @Column PlanStatus status = PlanStatus.active;
    mixin AuditTrail;
}
