/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.repositories;

import std.string : toLower;
import vibe.data.json;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.persistence.mappers;

@safe:

/// Generic repository adapter: maps entities to documents of `T.collection`.
class DocumentRepository(T) : IRepository!T {
    protected IDocumentStorage storage;

    this(IDocumentStorage storage) { this.storage = storage; }

    T[] findAll(TenantId tenant) {
        T[] r;
        foreach (doc; storage.list(T.collection, tenant)) r ~= fromDocument!T(doc);
        return r;
    }

    bool tryFind(TenantId tenant, string id, out T result) {
        auto doc = storage.get(T.collection, tenant, id);
        if (doc.type != Json.Type.object) return false;
        result = fromDocument!T(doc);
        return true;
    }

    void save(T entity) { storage.put(T.collection, entity.tenantId, entity.id, toDocument(entity)); }

    bool remove(TenantId tenant, string id) { return storage.remove(T.collection, tenant, id); }

    size_t count(TenantId tenant) { return storage.list(T.collection, tenant).length; }
}

/// User repository with global (cross-tenant) username lookup.
class DocumentUserRepository : DocumentRepository!User, IUserRepository {
    this(IDocumentStorage storage) { super(storage); }

    bool tryFindByUsername(string username, out User result) {
        immutable u = username.toLower;
        foreach (doc; storage.listAll(User.collection)) {
            auto user = fromDocument!User(doc);
            if (user.username == u) { result = user; return true; }
        }
        return false;
    }

    size_t countAll() { return storage.listAll(User.collection).length; }

    // Re-export base implementations to satisfy the interface.
    override T[] findAll(TenantId tenant) { return super.findAll(tenant); }
    override bool tryFind(TenantId tenant, string id, out User result) { return super.tryFind(tenant, id, result); }
    override void save(User entity) { super.save(entity); }
    override bool remove(TenantId tenant, string id) { return super.remove(tenant, id); }
    override size_t count(TenantId tenant) { return super.count(tenant); }

    private alias T = User;
}
