/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.storages.cached;

import vibe.core.sync : scopedMutexLock, TaskMutex;
import vibe.data.json : Json;
import uim.platform.defense.persistence.storages.memory : MemoryDocumentStore;
import uim.platform.defense.ports.storages;

@safe:

/// Write-through cache decorator for remote stores (PostgreSQL, MongoDB).
/// Each collection is read once; reads are served from memory, writes go to the store first.
/// The database drivers let other fibers run while they wait. One lock therefore covers store and cache:
/// a read that starts during a write sees its result, and a collection is never loaded twice.
/// Suitable for a single service instance; disable it (storage.cache = false) when scaling out.
class CachedDocumentStore : IDocumentStore {
    private IDocumentStore inner;
    private MemoryDocumentStore cache;
    private bool[string] warm;
    private TaskMutex mutex;

    this(IDocumentStore inner) {
        this.inner = inner;
        this.cache = new MemoryDocumentStore;
        this.mutex = new TaskMutex;
    }

    string kind() const { return inner.kind ~ "+cache"; }

    Json[] list(string collection, string tenantId = null) {
        auto lock = scopedMutexLock(mutex);
        prime(collection);
        return cache.list(collection, tenantId);
    }

    Json find(string collection, string id) {
        auto lock = scopedMutexLock(mutex);
        prime(collection);
        return cache.find(collection, id);
    }

    void upsert(string collection, string id, Json document) {
        auto lock = scopedMutexLock(mutex);
        prime(collection);
        inner.upsert(collection, id, document);
        cache.upsert(collection, id, document);
    }

    bool remove(string collection, string id) {
        auto lock = scopedMutexLock(mutex);
        prime(collection);
        auto removed = inner.remove(collection, id);
        cache.remove(collection, id);
        return removed;
    }

    size_t count(string collection) {
        auto lock = scopedMutexLock(mutex);
        prime(collection);
        return cache.count(collection);
    }

    bool healthy() { return inner.healthy(); }

    private void prime(string collection) {
        if (collection in warm) return;
        foreach (doc; inner.list(collection))
            if (auto id = "id" in doc)
                cache.upsert(collection, id.get!string, doc);
        warm[collection] = true;
    }
}

unittest {
    auto backing = new MemoryDocumentStore;
    backing.upsert("c", "a", Json(["id": Json("a")]));
    auto store = new CachedDocumentStore(backing);
    assert(store.count("c") == 1);
    store.upsert("c", "b", Json(["id": Json("b")]));
    assert(backing.count("c") == 2);
}
