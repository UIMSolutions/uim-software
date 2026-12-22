/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.persistence.repositories;

import std.string : toLower;
import vibe.data.json : Json;
import uim.platform.siem.domain;
import uim.platform.siem.persistence.mappers;
import uim.platform.siem.ports;

@safe:

/// Repository of a business entity on top of any document store (memory, file, PostgreSQL, MongoDB).
class DocumentRepository(T) : IRepository!T if (isEntity!T) {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    /// Keys are scoped by tenant: an id chosen by one tenant never touches the object of another one.
    private static string keyOf(TenantId tenantId, string id) {
        return tenantId ~ ":" ~ id;
    }

    /// Moves documents stored by earlier versions under their plain id to the tenant key (once, at startup).
    size_t migrateKeys() {
        size_t moved;
        store.batch({
            foreach (doc; store.list(T.collection)) {
                if ("_key" in doc) continue;
                auto item = toDomain!T(doc);
                if (!item.tenantId.length || !item.id.length) continue;
                if (!exists(item.tenantId, item.id)) {
                    immutable key = keyOf(item.tenantId, item.id);
                    doc["_key"] = key;
                    store.upsert(T.collection, key, doc);
                }
                store.remove(T.collection, item.id);
                moved++;
            }
        });
        return moved;
    }

    T[] findAll(TenantId tenantId) {
        T[] items;
        foreach (doc; store.list(T.collection, tenantId))
            items ~= toDomain!T(doc);
        return items;
    }

    bool tryFind(TenantId tenantId, string id, out T item) {
        auto doc = store.find(T.collection, keyOf(tenantId, id));
        if (doc.type != Json.Type.object) return false;
        auto candidate = toDomain!T(doc);
        if (candidate.tenantId != tenantId) return false;
        item = candidate;
        return true;
    }

    bool exists(TenantId tenantId, string id) {
        T ignored;
        return tryFind(tenantId, id, ignored);
    }

    void save(T item) {
        auto record = toRecord(item);
        immutable key = keyOf(item.tenantId, item.id);
        record["_key"] = key;
        store.upsert(T.collection, key, record);
    }

    bool remove(TenantId tenantId, string id) {
        if (!exists(tenantId, id)) return false;
        return store.remove(T.collection, keyOf(tenantId, id));
    }

    size_t countAll() {
        return store.count(T.collection);
    }
}

/// Users of the local IAM on top of a document store. Usernames are unique within a tenant.
class DocumentUserRepository : IUserRepository {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    User[] findAll(TenantId tenantId) {
        User[] users;
        foreach (doc; store.list(User.collection, tenantId))
            users ~= toDomain!User(doc);
        return users;
    }

    bool tryFindById(UserId id, out User user) {
        auto doc = store.find(User.collection, id);
        if (doc.type != Json.Type.object) return false;
        user = toDomain!User(doc);
        return true;
    }

    bool tryFindByUsername(TenantId tenantId, string username, out User user) {
        auto wanted = username.toLower;
        foreach (doc; store.list(User.collection, tenantId)) {
            auto candidate = toDomain!User(doc);
            if (candidate.tenantId == tenantId && candidate.username.toLower == wanted) {
                user = candidate;
                return true;
            }
        }
        return false;
    }

    void save(User user) {
        store.upsert(User.collection, user.id, toRecord(user));
    }

    bool remove(UserId id) {
        return store.remove(User.collection, id);
    }

    size_t countAll() {
        return store.count(User.collection);
    }
}

/// Custom roles on top of a document store.
class DocumentRoleRepository : IRoleRepository {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    RoleDefinition[] findAll(TenantId tenantId) {
        RoleDefinition[] roles;
        foreach (doc; store.list(RoleDefinition.collection, tenantId))
            roles ~= toDomain!RoleDefinition(doc);
        return roles;
    }

    bool tryFind(TenantId tenantId, RoleId id, out RoleDefinition role) {
        auto doc = store.find(RoleDefinition.collection, id);
        if (doc.type != Json.Type.object) return false;
        auto candidate = toDomain!RoleDefinition(doc);
        if (candidate.tenantId != tenantId) return false;
        role = candidate;
        return true;
    }

    bool tryFindByName(TenantId tenantId, string name, out RoleDefinition role) {
        foreach (r; findAll(tenantId))
            if (r.name == name) {
                role = r;
                return true;
            }
        return false;
    }

    void save(RoleDefinition role) {
        store.upsert(RoleDefinition.collection, role.id, toRecord(role));
    }

    bool remove(TenantId tenantId, RoleId id) {
        RoleDefinition ignored;
        return tryFind(tenantId, id, ignored) && store.remove(RoleDefinition.collection, id);
    }
}

/// Tenant registry on top of a document store (global collection, the key is the tenant id).
class DocumentTenantRepository : ITenantRepository {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    Tenant[] findAll() {
        Tenant[] tenants;
        foreach (doc; store.list(Tenant.collection))
            tenants ~= toDomain!Tenant(doc);
        return tenants;
    }

    bool tryFind(TenantId id, out Tenant tenant) {
        auto doc = store.find(Tenant.collection, id);
        if (doc.type != Json.Type.object) return false;
        tenant = toDomain!Tenant(doc);
        return true;
    }

    void save(Tenant tenant) {
        store.upsert(Tenant.collection, tenant.id, toRecord(tenant));
    }

    bool remove(TenantId id) {
        return store.remove(Tenant.collection, id);
    }
}

/// Notifications on top of a document store.
class DocumentNotificationRepository : INotificationRepository {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    Notification[] findAll(TenantId tenantId) {
        Notification[] items;
        foreach (doc; store.list(Notification.collection, tenantId))
            items ~= toDomain!Notification(doc);
        return items;
    }

    bool tryFind(TenantId tenantId, NotificationId id, out Notification item) {
        auto doc = store.find(Notification.collection, id);
        if (doc.type != Json.Type.object) return false;
        auto candidate = toDomain!Notification(doc);
        if (candidate.tenantId != tenantId) return false;
        item = candidate;
        return true;
    }

    void save(Notification item) {
        store.upsert(Notification.collection, item.id, toRecord(item));
    }

    bool remove(TenantId tenantId, NotificationId id) {
        Notification ignored;
        return tryFind(tenantId, id, ignored) && store.remove(Notification.collection, id);
    }
}

/// Metadata of stored files on top of a document store (the content lives in an IBlobStore).
class DocumentFileRepository : IFileRepository {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    StoredFile[] findAll(TenantId tenantId) {
        StoredFile[] items;
        foreach (doc; store.list(StoredFile.collection, tenantId))
            items ~= toDomain!StoredFile(doc);
        return items;
    }

    bool tryFind(TenantId tenantId, FileId id, out StoredFile file) {
        auto doc = store.find(StoredFile.collection, id);
        if (doc.type != Json.Type.object) return false;
        auto candidate = toDomain!StoredFile(doc);
        if (candidate.tenantId != tenantId) return false;
        file = candidate;
        return true;
    }

    void save(StoredFile file) {
        store.upsert(StoredFile.collection, file.id, toRecord(file));
    }

    bool remove(TenantId tenantId, FileId id) {
        StoredFile ignored;
        return tryFind(tenantId, id, ignored) && store.remove(StoredFile.collection, id);
    }

    size_t countAll() {
        return store.count(StoredFile.collection);
    }
}

unittest {
    import uim.platform.siem.persistence.storages.memory : MemoryDocumentStore;

    auto store = new MemoryDocumentStore;
    auto repo = new DocumentRepository!Asset(store);
    Asset asset;
    asset.id = "S1";
    asset.tenantId = "t1";
    asset.name = "Domain controller";
    repo.save(asset);
    Asset found;
    assert(repo.tryFind("t1", "S1", found) && found.name == "Domain controller");
    assert(!repo.tryFind("t2", "S1", found));    // tenant isolation
    assert(!repo.remove("t2", "S1"));

    // Two tenants may use the same id without overwriting each other.
    asset.tenantId = "t2";
    asset.name = "File server";
    repo.save(asset);
    assert(repo.tryFind("t1", "S1", found) && found.name == "Domain controller");
    assert(repo.tryFind("t2", "S1", found) && found.name == "File server");
    assert(repo.remove("t1", "S1") && repo.exists("t2", "S1"));

    // Documents of earlier versions are moved to the tenant key once.
    asset.id = "OLD";
    asset.name = "Legacy";
    store.upsert(Asset.collection, "OLD", toRecord(asset));
    assert(!repo.exists("t2", "OLD"));
    assert(repo.migrateKeys() == 1 && repo.migrateKeys() == 0);
    assert(repo.tryFind("t2", "OLD", found) && found.name == "Legacy" && repo.countAll() == 2);

    // The same username may exist in two tenants.
    auto users = new DocumentUserRepository(store);
    User a, b;
    a.id = "U1"; a.tenantId = "t1"; a.username = "admin";
    b.id = "U2"; b.tenantId = "t2"; b.username = "admin";
    users.save(a);
    users.save(b);
    User u;
    assert(users.tryFindByUsername("t2", "ADMIN", u) && u.id == "U2");
    assert(!users.tryFindByUsername("t3", "admin", u));

    auto roles = new DocumentRoleRepository(store);
    RoleDefinition r;
    r.id = "R1"; r.tenantId = "t1"; r.name = "ThreatHunter"; r.scopes = ["Display", "Engineer"];
    roles.save(r);
    RoleDefinition back;
    assert(roles.tryFindByName("t1", "ThreatHunter", back) && back.scopes == ["Display", "Engineer"]);
    assert(!roles.tryFind("t2", "R1", back));
}
