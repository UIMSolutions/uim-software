/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.ports.repositories.repository;

import uim.software.asset_performance.domain;

@safe:

/// Driven port: tenant-scoped persistence of one aggregate type.
interface IRepository(T) {
    T[] findAll(TenantId tenant);
    bool tryFind(TenantId tenant, string id, out T result);
    void save(T entity);
    bool remove(TenantId tenant, string id);
    size_t count(TenantId tenant);
}

/// Driven port for identities. Usernames are unique across tenants.
interface IUserRepository : IRepository!User {
    bool tryFindByUsername(string username, out User result);
    size_t countAll();
}
