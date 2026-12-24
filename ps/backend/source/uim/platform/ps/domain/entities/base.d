/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.base;

import uim.platform.ps.domain.types;

@safe:

/// Identity of every business object: key (unique within the tenant) and owning tenant.
mixin template EntityKey() {
    @System string id;
    @System TenantId tenantId;
}

/// Audit trail of every business object.
mixin template AuditTrail() {
    @System UserId createdBy;
    @System UserId modifiedBy;
    @System @DateTimeValue string createdAt;
    @System @DateTimeValue string modifiedAt;
}

/// Who released the object and when (maintained by the system).
mixin template ReleaseInfo() {
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
}

/// True for structs that are declared as entities (have an entity set and a collection).
enum isEntity(T) = is(T == struct) && __traits(hasMember, T, "entitySet") && __traits(hasMember, T, "collection");
