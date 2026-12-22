/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.cached;

import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.persistence.storages.memory : MemoryDocumentStore;
import uim.platform.asset_strategy_performance.ports.storages;

@safe:

/// Write-through cache decorator for remote stores (PostgreSQL, MongoDB).
/// Each collection is read once; reads are served from memory, writes go to the store first.
/// Suitable for a single service instance; disable it (storage.cache = false) when scaling out.
class CachedDocumentStore : IDocumentStore {
    private IDocumentStore inner;
    private MemoryDocumentStore cache;
    private bool[string] warm;

    this(IDocumentStore inner) {
        this.inner = inner;
        this.cache = new MemoryDocumentStore;
    }

    string kind() const { return inner.kind ~ "+cache"; }

    Json[] list(string collection, string tenantId = null) {
        prime(collection);
        return cache.list(collection, tenantId);
    }

    Json find(string collection, string id) {
        prime(collection);
        return cache.find(collection, id);
    }

    void upsert(string collection, string id, Json document) {
        prime(collection);
        inner.upsert(collection, id, document);
        cache.upsert(collection, id, document);
    }

    bool remove(string collection, string id) {
        prime(collection);
        auto removed = inner.remove(collection, id);
        cache.remove(collection, id);
        return removed;
    }

    size_t count(string collection) {
        prime(collection);
        return cache.count(collection);
    }

    void batch(scope void delegate() @safe work) { inner.batch(work); }

    bool healthy() { return inner.healthy(); }

    private void prime(string collection) {
        if (collection in warm) return;
        foreach (doc; inner.list(collection))
            cache.upsert(collection, storageKey(doc), doc);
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
