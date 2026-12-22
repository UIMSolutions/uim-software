/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.base;

import uim.platform.asset_strategy_performance.domain.types;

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

/// Release information of the versioned engineering objects (maintained by the system).
mixin template ReleaseInfo() {
    @Column string revision = "A";                        /// incremented by every revision of a released object
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
}

/// Due date of open work items (failure mode mitigations).
mixin template DueDate() {
    @Column @DateValue string dueDate;
    @System bool overdue;                                 /// due date passed and still open (system)
}

/// True for structs that are declared as entities (have an entity set and a collection).
enum isEntity(T) = is(T == struct) && __traits(hasMember, T, "entitySet") && __traits(hasMember, T, "collection");
