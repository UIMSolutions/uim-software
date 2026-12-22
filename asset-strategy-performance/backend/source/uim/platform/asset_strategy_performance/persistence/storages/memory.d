/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.memory;

import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.ports.storages;

@safe:

/// Volatile in-process store (development, tests, demos). Documents are deep-copied on the way in and out.
class MemoryDocumentStore : IDocumentStore {
    private Json[string][string] collections;

    string kind() const { return "memory"; }

    Json[] list(string collection, string tenantId = null) {
        Json[] result;
        if (auto docs = collection in collections)
            foreach (doc; *docs)
                if (!tenantId.length || matchesTenant(doc, tenantId))
                    result ~= doc.clone;
        return result;
    }

    Json find(string collection, string id) {
        if (auto docs = collection in collections)
            if (auto doc = id in *docs)
                return doc.clone;
        return Json.undefined;
    }

    void upsert(string collection, string id, Json document) {
        collections[collection][id] = document.clone;
    }

    bool remove(string collection, string id) {
        if (auto docs = collection in collections) {
            if (id in *docs) {
                (*docs).remove(id);
                return true;
            }
        }
        return false;
    }

    size_t count(string collection) {
        if (auto docs = collection in collections)
            return docs.length;
        return 0;
    }

    void batch(scope void delegate() @safe work) { work(); }

    bool healthy() { return true; }
}

/// True if the document belongs to the tenant.
bool matchesTenant(Json doc, string tenantId) {
    auto t = "tenantId" in doc;
    return t !is null && t.type == Json.Type.string && t.get!string == tenantId;
}

unittest {
    auto store = new MemoryDocumentStore;
    auto doc = Json(["id": Json("1"), "tenantId": Json("t1")]);
    store.upsert("c", "1", doc);
    doc["tenantId"] = "mutated";
    assert(store.list("c", "t1").length == 1);
    assert(store.list("c", "t2").length == 0);
    assert(store.remove("c", "1") && store.count("c") == 0);
}
