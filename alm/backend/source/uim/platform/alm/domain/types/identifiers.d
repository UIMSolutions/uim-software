/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.types.identifiers;

@safe:

alias SolutionId = string;
alias ProjectId = string;
alias TaskId = string;
alias TestPlanId = string;
alias TestCaseId = string;
alias DefectId = string;
alias ReleaseId = string;
alias DeploymentId = string;
alias EnvironmentId = string;
alias AlertId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
