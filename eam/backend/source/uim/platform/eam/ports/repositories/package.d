/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.ports.repositories;

import uim.platform.eam.domain;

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

/// Driven port: identities of the local IAM. Usernames are unique within a tenant.
interface IUserRepository {
    User[] findAll(TenantId tenantId);
    bool tryFindById(UserId id, out User user);
    /// The user of a tenant with that (case-insensitive) username.
    bool tryFindByUsername(TenantId tenantId, string username, out User user);
    /// All users with that username across tenants (login without a tenant).
    User[] findByUsername(string username);
    void save(User user);
    bool remove(UserId id);
    size_t countAll();
}

/// Driven port: tenant registry of the multi-tenant service.
interface ITenantRepository {
    Tenant[] findAll();
    bool tryFind(TenantId id, out Tenant tenant);
    void save(Tenant tenant);
    bool remove(TenantId id);
    size_t countAll();
}

/// Driven port: removes all data of a tenant (business objects and users) when it is offboarded.
interface ITenantDataPurger {
    /// Returns the number of removed documents.
    size_t purge(TenantId tenantId);
}
