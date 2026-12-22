/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.ports.repositories;

import uim.platform.asset_strategy_performance.domain;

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
    bool tryFindByUsername(TenantId tenantId, string username, out User user);
    void save(User user);
    bool remove(UserId id);
    size_t countAll();
}

/// Driven port: custom roles of the tenants.
interface IRoleRepository {
    RoleDefinition[] findAll(TenantId tenantId);
    bool tryFind(TenantId tenantId, RoleId id, out RoleDefinition role);
    bool tryFindByName(TenantId tenantId, string name, out RoleDefinition role);
    void save(RoleDefinition role);
    bool remove(TenantId tenantId, RoleId id);
}

/// Driven port: tenant registry.
interface ITenantRepository {
    Tenant[] findAll();
    bool tryFind(TenantId id, out Tenant tenant);
    void save(Tenant tenant);
    bool remove(TenantId id);
}

/// Driven port: notification center.
interface INotificationRepository {
    Notification[] findAll(TenantId tenantId);
    bool tryFind(TenantId tenantId, NotificationId id, out Notification item);
    void save(Notification item);
    bool remove(TenantId tenantId, NotificationId id);
}

/// Driven port: metadata of the stored files of the tenants.
interface IFileRepository {
    StoredFile[] findAll(TenantId tenantId);
    bool tryFind(TenantId tenantId, FileId id, out StoredFile file);
    void save(StoredFile file);
    bool remove(TenantId tenantId, FileId id);
    size_t countAll();
}
