/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.budget_trigger;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Mission-driven budget / spending event.
struct BudgetTrigger {
    enum entitySet = "budget-triggers";
    enum collection = "defense_budget_triggers";
    enum icon = "sap-icon://money-bills";

    mixin EntityKey;
    @Required @Column @Ref("missions") string missionPlanId;
    @Column string sourceProcess;
    @Required @Column @Range(0, 1e12) double amount = 0;
    @Required @Column @Code(3) string currency = "EUR";
    @LongText string triggerReason;
    @Column BudgetTriggerStatus status = BudgetTriggerStatus.requested;
    UserId approvedBy;
    mixin AuditTrail;
}
