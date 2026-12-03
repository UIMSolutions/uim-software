/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.ibp.domain.entities.base;
    import uim.platform.ibp.domain.entities.planning_area;
    import uim.platform.ibp.domain.entities.sop_cycle;
    import uim.platform.ibp.domain.entities.demand_plan;
    import uim.platform.ibp.domain.entities.supply_plan;
    import uim.platform.ibp.domain.entities.inventory_plan;
    import uim.platform.ibp.domain.entities.response_plan;
    import uim.platform.ibp.domain.entities.scenario;
    import uim.platform.ibp.domain.entities.workspace;
    import uim.platform.ibp.domain.entities.user;
}

/// All business entities, in launchpad order (model → S&OP → plan → respond → simulate → collaborate).
alias BusinessEntities = AliasSeq!(PlanningArea, SopCycle, DemandPlan, SupplyPlan, InventoryPlan,
    ResponsePlan, Scenario, Workspace);
