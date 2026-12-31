/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.ports.repositories;

import uim.platform.defense.domain;

@safe:

/// Driven port: tenant-aware repository of a business entity.
interface IRepository(T) if (isEntity!T) {
    T[] findAll(TenantId tenantId);
    bool tryFind(TenantId tenantId, string id, out T item);
    bool exists(TenantId tenantId, string id);
    void save(T item);
    bool remove(TenantId tenantId, string id);
    size_t countAll();
}

/// Driven port: custom roles of the local IAM. Names are unique per tenant, regardless of case.
interface IRoleRepository {
    RoleDefinition[] findAll(TenantId tenantId);
    bool tryFind(TenantId tenantId, string name, out RoleDefinition role);
    void save(RoleDefinition role);
    bool remove(TenantId tenantId, string name);
}

/// Driven port: identities of the local IAM.
interface IUserRepository {
    User[] findAll(TenantId tenantId);
    bool tryFindById(UserId id, out User user);
    bool tryFindByUsername(string username, out User user);
    void save(User user);
    bool remove(UserId id);
    size_t countAll();
}
