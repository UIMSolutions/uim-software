/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.repositories;

import std.string : toLower;
import vibe.data.json : Json;
import uim.platform.defense.domain;
import uim.platform.defense.persistence.mappers;
import uim.platform.defense.ports;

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

/// Users of the local IAM on top of a document store. Usernames are unique across tenants.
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

    bool tryFindByUsername(string username, out User user) {
        auto wanted = username.toLower;
        foreach (doc; store.list(User.collection)) {
            // Compare the raw field first: only the match is mapped to a domain object.
            auto name = "username" in doc;
            if (name is null || name.type != Json.Type.string || name.get!string.toLower != wanted) continue;
            user = toDomain!User(doc);
            return true;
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

/// Custom roles of the local IAM on top of a document store. The id is derived from tenant and name.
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

    bool tryFind(TenantId tenantId, string name, out RoleDefinition role) {
        auto doc = store.find(RoleDefinition.collection, RoleDefinition.idOf(tenantId, name));
        if (doc.type != Json.Type.object) return false;
        role = toDomain!RoleDefinition(doc);
        return true;
    }

    void save(RoleDefinition role) {
        store.upsert(RoleDefinition.collection, role.id, toRecord(role));
    }

    bool remove(TenantId tenantId, string name) {
        return store.remove(RoleDefinition.collection, RoleDefinition.idOf(tenantId, name));
    }
}

unittest {
    import uim.platform.defense.persistence.storages.memory : MemoryDocumentStore;

    auto repo = new DocumentRepository!MissionPlan(new MemoryDocumentStore);
    MissionPlan plan;
    plan.id = "M1";
    plan.tenantId = "t1";
    plan.name = "Op";
    repo.save(plan);
    MissionPlan found;
    assert(repo.tryFind("t1", "M1", found) && found.name == "Op");
    assert(!repo.tryFind("t2", "M1", found));    // tenant isolation
    assert(!repo.remove("t2", "M1"));
    assert(repo.remove("t1", "M1"));
}
