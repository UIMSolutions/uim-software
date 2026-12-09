/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.types.identifiers;

@safe:

alias WorkCenterId = string;
alias MaterialId = string;
alias ProductionOrderId = string;
alias OperationId = string;
alias ConfirmationId = string;
alias ConsumptionId = string;
alias BatchId = string;
alias InspectionId = string;
alias NonconformanceId = string;
alias DowntimeEventId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
