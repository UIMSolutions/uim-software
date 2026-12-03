/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.types.identifiers;

@safe:

alias WarehouseId = string;
alias StorageBinId = string;
alias ProductId = string;
alias StockItemId = string;
alias HandlingUnitId = string;
alias InboundDeliveryId = string;
alias OutboundDeliveryId = string;
alias WarehouseTaskId = string;
alias ResourceId = string;
alias PhysicalInventoryId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
