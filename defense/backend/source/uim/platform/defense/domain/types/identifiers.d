/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.types.identifiers;

@safe:

alias MissionPlanId = string;
alias ExerciseId = string;
alias ContingentId = string;
alias ReadinessProfileId = string;
alias RedeploymentOrderId = string;
alias MaintenanceTaskId = string;
alias BudgetTriggerId = string;
alias OfflineSyncRecordId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
