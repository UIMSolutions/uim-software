/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.types.identifiers;

@safe:

alias PlanningAreaId = string;
alias SopCycleId = string;
alias DemandPlanId = string;
alias SupplyPlanId = string;
alias InventoryPlanId = string;
alias ResponsePlanId = string;
alias ScenarioId = string;
alias WorkspaceId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
