/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.types.identifiers;

@safe:

alias AssetId = string;
alias ThreatIndicatorId = string;
alias CorrelationRuleId = string;
alias SecurityEventId = string;
alias AlertId = string;
alias IncidentId = string;
alias NotificationId = string;
alias RoleId = string;
alias FileId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data; also the provider tenant that operates the platform
/// (tenant administration) unless configured otherwise.
enum TenantId defaultTenant = "default";

/// Username of system postings (correlation engine, housekeeping).
enum string systemActor = "system";
