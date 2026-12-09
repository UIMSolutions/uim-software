/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.persistence.repositories;

import std.string : toLower;
import vibe.data.json : Json;
import uim.platform.eam.domain;
import uim.platform.eam.persistence.mappers;
import uim.platform.eam.ports;

@safe:

/// Repository of a business entity on top of any document store (memory, file, PostgreSQL, MongoDB).
class DocumentRepository(T) : IRepository!T if (isEntity!T) {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    T[] findAll(TenantId tenantId) {
        T[] items;
        foreach (doc; store.list(T.collection, tenantId))
            items ~= toDomain!T(doc);
        return items;
    }

    bool tryFind(TenantId tenantId, string id, out T item) {
        auto doc = store.find(T.collection, id);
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
        store.upsert(T.collection, item.id, toRecord(item));
    }

    bool remove(TenantId tenantId, string id) {
        if (!exists(tenantId, id)) return false;
        return store.remove(T.collection, id);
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
            if (candidate.username.toLower == wanted) {
                user = candidate;
                return true;
            }
        }
        return false;
    }

    User[] findByUsername(string username) {
        auto wanted = username.toLower;
        User[] result;
        foreach (doc; store.list(User.collection)) {
            auto candidate = toDomain!User(doc);
            if (candidate.username.toLower == wanted)
                result ~= candidate;
        }
        return result;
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

/// Tenant registry on top of a document store (provider data: the documents carry no tenantId).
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

    size_t countAll() {
        return store.count(Tenant.collection);
    }
}

/// Removes every business object and user of a tenant from the document store.
class DocumentTenantDataPurger : ITenantDataPurger {
    private IDocumentStore store;

    this(IDocumentStore store) {
        this.store = store;
    }

    size_t purge(TenantId tenantId) @trusted {
        if (!tenantId.length) return 0;
        size_t removed;
        string[] collections;
        static foreach (T; BusinessEntities)
            collections ~= T.collection;
        collections ~= User.collection;
        foreach (collection; collections)
            foreach (doc; store.list(collection, tenantId))
                if (auto id = "id" in doc)
                    if (id.type == Json.Type.string && store.remove(collection, id.get!string))
                        removed++;
        return removed;
    }
}

unittest {
    import uim.platform.eam.persistence.storages.memory : MemoryDocumentStore;

    auto store = new MemoryDocumentStore;
    auto repo = new DocumentRepository!FunctionalLocation(store);
    FunctionalLocation area;
    area.id = "S1";
    area.tenantId = "t1";
    area.name = "Hamburg plant";
    repo.save(area);
    FunctionalLocation found;
    assert(repo.tryFind("t1", "S1", found) && found.name == "Hamburg plant");
    assert(!repo.tryFind("t2", "S1", found));    // tenant isolation
    assert(!repo.remove("t2", "S1"));
    assert(repo.remove("t1", "S1"));

    // Usernames are unique per tenant; the purge removes only the tenant's data.
    auto users = new DocumentUserRepository(store);
    User a, b;
    a.id = "U1"; a.tenantId = "t1"; a.username = "admin";
    b.id = "U2"; b.tenantId = "t2"; b.username = "Admin";
    users.save(a);
    users.save(b);
    User u;
    assert(users.tryFindByUsername("t2", "ADMIN", u) && u.id == "U2");
    assert(users.findByUsername("admin").length == 2);
    repo.save(area);
    assert(new DocumentTenantDataPurger(store).purge("t1") == 2);
    assert(users.findByUsername("admin").length == 1 && repo.countAll() == 0);
}
