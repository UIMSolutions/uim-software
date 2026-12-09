/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.persistence.repositories;

import std.string : toLower;
import vibe.data.json : Json;
import neko.services.mes.domain;
import neko.services.mes.persistence.mappers;
import neko.services.mes.ports;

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
            auto candidate = toDomain!User(doc);
            if (candidate.username.toLower == wanted) {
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

unittest {
    import neko.services.mes.persistence.storages.memory : MemoryDocumentStore;

    auto repo = new DocumentRepository!WorkCenter(new MemoryDocumentStore);
    WorkCenter area;
    area.id = "S1";
    area.tenantId = "t1";
    area.name = "Assembly line 1";
    repo.save(area);
    WorkCenter found;
    assert(repo.tryFind("t1", "S1", found) && found.name == "Assembly line 1");
    assert(!repo.tryFind("t2", "S1", found));    // tenant isolation
    assert(!repo.remove("t2", "S1"));
    assert(repo.remove("t1", "S1"));
}
