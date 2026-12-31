/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.base;

import uim.platform.bw.domain.types;

@safe:

/// Identity of every business object: technical key and owning tenant.
mixin template EntityKey() {
    @System string id;
    @System TenantId tenantId;
}

/// Business identity of a warehouse object: technical name (unique per entity set and tenant, uppercase,
/// e.g. 0MATERIAL or ZSALES_01) and description. The technical name is the key in transports and lineage.
mixin template WarehouseName() {
    @Required @Column string technicalName;
    @Required @Column string name;
}

/// Audit trail of every business object.
mixin template AuditTrail() {
    @System UserId createdBy;
    @System UserId modifiedBy;
    @System @DateTimeValue string createdAt;
    @System @DateTimeValue string modifiedAt;
}

/// Activation trail of objects with an object version: who activated it last and when (system).
mixin template ActivationTrail() {
    @System UserId activatedBy;
    @System @DateTimeValue string activatedAt;
}

/// True for structs that are declared as entities (have an entity set and a collection).
enum isEntity(T) = is(T == struct) && __traits(hasMember, T, "entitySet") && __traits(hasMember, T, "collection");

/// True for warehouse objects with a technical name.
enum isWarehouseObject(T) = isEntity!T && __traits(hasMember, T, "technicalName");
