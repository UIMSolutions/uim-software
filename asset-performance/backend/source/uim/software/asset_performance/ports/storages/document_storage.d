/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.ports.storages.document_storage;

import vibe.data.json : Json;

@safe:

/// Driven port: low-level document store (memory, file, SQLite, PostgreSQL, MongoDB).
/// Documents are JSON objects addressed by (collection, tenant, id).
interface IDocumentStorage {
    /// Short name of the backend, e.g. "memory" or "mongodb".
    string kind() const;
    Json[] list(string collection, string tenant);
    Json[] listAll(string collection);
    /// Returns Json.undefined when the document does not exist.
    Json get(string collection, string tenant, string id);
    void put(string collection, string tenant, string id, Json document);
    bool remove(string collection, string tenant, string id);
    /// Cheap connectivity check for health endpoints.
    bool ping();
}
