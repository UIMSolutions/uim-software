/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.ewm.domain.entities.base;
    import uim.platform.ewm.domain.entities.planning_area;
    import uim.platform.ewm.domain.entities.sop_cycle;
    import uim.platform.ewm.domain.entities.demand_plan;
    import uim.platform.ewm.domain.entities.supply_plan;
    import uim.platform.ewm.domain.entities.inventory_plan;
    import uim.platform.ewm.domain.entities.response_plan;
    import uim.platform.ewm.domain.entities.scenario;
    import uim.platform.ewm.domain.entities.workspace;
    import uim.platform.ewm.domain.entities.user;
}

/// All business entities, in launchpad order (model → S&OP → plan → respond → simulate → collaborate).
alias BusinessEntities = AliasSeq!(PlanningArea, SopCycle, DemandPlan, SupplyPlan, InventoryPlan,
    ResponsePlan, Scenario, Workspace);
