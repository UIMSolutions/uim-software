/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.storages.memory;

import vibe.data.json;
import uim.software.asset_performance.ports.storages;

@safe:

/// Volatile in-process storage (default; ideal for tests and demos).
class MemoryDocumentStorage : IDocumentStorage {
    protected Json[string][string][string] data; // collection -> tenant -> id -> document

    string kind() const { return "memory"; }

    Json[] list(string collection, string tenant) {
        Json[] r;
        if (auto c = collection in data)
            if (auto t = tenant in *c)
                foreach (doc; *t) r ~= doc.clone;
        return r;
    }

    Json[] listAll(string collection) {
        Json[] r;
        if (auto c = collection in data)
            foreach (tenantDocs; *c) foreach (doc; tenantDocs) r ~= doc.clone;
        return r;
    }

    Json get(string collection, string tenant, string id) {
        if (auto c = collection in data)
            if (auto t = tenant in *c)
                if (auto d = id in *t) return d.clone;
        return Json.undefined;
    }

    void put(string collection, string tenant, string id, Json document) {
        data[collection][tenant][id] = document.clone;
    }

    bool remove(string collection, string tenant, string id) {
        if (auto c = collection in data)
            if (auto t = tenant in *c)
                return (*t).remove(id);
        return false;
    }

    bool ping() { return true; }
}
