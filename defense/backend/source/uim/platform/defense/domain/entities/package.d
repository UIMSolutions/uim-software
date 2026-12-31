/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.defense.domain.entities.base;
    import uim.platform.defense.domain.entities.mission_plan;
    import uim.platform.defense.domain.entities.exercise;
    import uim.platform.defense.domain.entities.contingent;
    import uim.platform.defense.domain.entities.readiness_profile;
    import uim.platform.defense.domain.entities.redeployment_order;
    import uim.platform.defense.domain.entities.maintenance_task;
    import uim.platform.defense.domain.entities.budget_trigger;
    import uim.platform.defense.domain.entities.offline_sync_record;
    import uim.platform.defense.domain.entities.user;
    import uim.platform.defense.domain.entities.role;
}

/// All business entities, in launchpad order.
alias BusinessEntities = AliasSeq!(MissionPlan, Exercise, Contingent, ReadinessProfile,
    RedeploymentOrder, MaintenanceTask, BudgetTrigger, OfflineSyncRecord);
