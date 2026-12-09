/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.types.identifiers;

@safe:

alias PlantId = string;
alias StorageLocationId = string;
alias MaterialId = string;
alias VendorId = string;
alias InfoRecordId = string;
alias RequisitionId = string;
alias PurchaseOrderId = string;
alias GoodsReceiptId = string;
alias StockItemId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data.
enum TenantId defaultTenant = "default";
