/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.storages.file;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : buildPath;
import vibe.core.log;
import vibe.data.json;
import uim.software.asset_performance.persistence.storages.memory;

@safe:

/// JSON-file storage: one file per collection (`<dir>/<collection>.json`), cached in memory and
/// rewritten atomically (temp file + rename) on every change. Suited to single-instance setups.
class FileDocumentStorage : MemoryDocumentStorage {
    private string dir;
    private bool[string] loaded;

    this(string dir) @trusted {
        this.dir = dir;
        mkdirRecurse(dir);
    }

    override string kind() const { return "file"; }

    override Json[] list(string collection, string tenant) { load(collection); return super.list(collection, tenant); }
    override Json[] listAll(string collection) { load(collection); return super.listAll(collection); }
    override Json get(string collection, string tenant, string id) { load(collection); return super.get(collection, tenant, id); }

    override void put(string collection, string tenant, string id, Json document) {
        load(collection);
        super.put(collection, tenant, id, document);
        flush(collection);
    }

    override bool remove(string collection, string tenant, string id) {
        load(collection);
        immutable removed = super.remove(collection, tenant, id);
        if (removed) flush(collection);
        return removed;
    }

    override bool ping() @trusted { return exists(dir); }

    private string fileOf(string collection) { return buildPath(dir, collection ~ ".json"); }

    private void load(string collection) @trusted {
        if (collection in loaded) return;
        loaded[collection] = true;
        immutable path = fileOf(collection);
        if (!exists(path)) return;
        auto root = parseJsonString(readText(path));
        foreach (string tenant, docs; root)
            foreach (string id, doc; docs)
                data[collection][tenant][id] = doc;
        logInfo("file storage: loaded %s", path);
    }

    private void flush(string collection) @trusted {
        auto root = Json.emptyObject;
        if (auto c = collection in data)
            foreach (tenant, docs; *c) {
                auto t = Json.emptyObject;
                foreach (id, doc; docs) t[id] = doc;
                root[tenant] = t;
            }
        immutable path = fileOf(collection), tmp = path ~ ".tmp";
        write(tmp, root.toPrettyString());
        rename(tmp, path);
    }
}
