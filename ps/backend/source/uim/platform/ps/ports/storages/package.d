/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.ports.storages;

import vibe.data.json : Json;

@safe:

/// Driven port: low-level document store. Every business object is stored as a JSON document
/// in a named collection. Implemented by the memory, file, PostgreSQL and MongoDB adapters.
interface IDocumentStore {
    /// Short technical name ("memory", "file", "postgres", "mongodb").
    string kind() const;

    /// All documents of a collection, optionally restricted to a tenant (empty = all tenants).
    Json[] list(string collection, string tenantId = null);

    /// The document with the given id or Json.undefined.
    Json find(string collection, string id);

    /// Inserts or replaces a document. The document must contain "id" (and "tenantId" for tenant data).
    void upsert(string collection, string id, Json document);

    /// Removes a document; returns false if it did not exist.
    bool remove(string collection, string id);

    /// Number of documents in a collection (all tenants).
    size_t count(string collection);

    /// Runs several changes as one unit of work. Stores that rewrite whole files save them once at the end,
    /// at the latest when this call returns; it is not a transaction (changes made before an error are kept).
    void batch(scope void delegate() @safe work);

    /// True if the backing store is reachable.
    bool healthy();
}

/// Key under which a document is stored. Business objects are stored per tenant ("_key" = tenant ':' id), so the
/// same client-supplied id in two tenants never addresses the same document; other documents use their id.
string storageKey(Json document) {
    foreach (name; ["_key", "id"])
        if (auto p = name in document)
            if (p.type == Json.Type.string) return p.get!string;
    return "";
}
