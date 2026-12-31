/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.file;

import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : buildPath;
import vibe.data.json : Json, parseJsonString;
import uim.platform.asset_strategy_performance.domain.exceptions : StorageUnavailableException;
import uim.platform.asset_strategy_performance.persistence.storages.memory : MemoryDocumentStore;
import uim.platform.asset_strategy_performance.ports.storages;

@safe:

/// Durable single-node store: one pretty-printed JSON file per collection (<dir>/<collection>.json).
/// Collections are loaded lazily and rewritten atomically (temp file + rename) after every change,
/// or once at the end of a batch.
class FileDocumentStore : IDocumentStore {
    private string directory;
    private MemoryDocumentStore cache;
    private bool[string] loaded;
    private int batches;            // depth of the running batches
    private bool[string] dirty;     // collections changed in them

    this(string directory) {
        this.directory = directory;
        this.cache = new MemoryDocumentStore;
        () @trusted { if (!exists(directory)) mkdirRecurse(directory); }();
    }

    string kind() const { return "file"; }

    Json[] list(string collection, string tenantId = null) {
        load(collection);
        return cache.list(collection, tenantId);
    }

    Json find(string collection, string id) {
        load(collection);
        return cache.find(collection, id);
    }

    void upsert(string collection, string id, Json document) {
        load(collection);
        cache.upsert(collection, id, document);
        flush(collection);
    }

    bool remove(string collection, string id) {
        load(collection);
        auto removed = cache.remove(collection, id);
        if (removed) flush(collection);
        return removed;
    }

    size_t count(string collection) {
        load(collection);
        return cache.count(collection);
    }

    void batch(scope void delegate() @safe work) {
        batches++;
        try work();
        finally {
            if (--batches == 0)
                foreach (collection; dirty.keys) flush(collection);
        }
    }

    bool healthy() {
        return (() @trusted => exists(directory))();
    }

    private string fileOf(string collection) const {
        return buildPath(directory, collection ~ ".json");
    }

    private void load(string collection) {
        if (collection in loaded) return;
        loaded[collection] = true;
        auto path = fileOf(collection);
        if (!(() @trusted => exists(path))()) return;
        try {
            auto docs = parseJsonString((() @trusted => readText(path))());
            foreach (doc; docs.byValue)
                cache.upsert(collection, storageKey(doc), doc);
        } catch (Exception e) {
            throw new StorageUnavailableException("cannot read " ~ path ~ ": " ~ e.msg);
        }
    }

    private void flush(string collection) {
        if (batches > 0) {
            dirty[collection] = true;
            return;
        }
        auto arr = Json.emptyArray;
        foreach (doc; cache.list(collection)) arr ~= doc;
        auto path = fileOf(collection);
        auto tmp = path ~ ".tmp";
        try {
            () @trusted {
                write(tmp, arr.toPrettyString());
                rename(tmp, path);
            }();
            dirty.remove(collection);       // a failed write is repeated with the next batch
        } catch (Exception e) {
            throw new StorageUnavailableException("cannot write " ~ path ~ ": " ~ e.msg);
        }
    }
}

unittest {
    import std.file : tempDir, rmdirRecurse;
    import std.conv : to;
    import std.datetime.systime : Clock;

    auto dir = buildPath(tempDir, "asp-file-store-" ~ Clock.currStdTime.to!string);
    scope (exit) () @trusted { rmdirRecurse(dir); }();
    auto store = new FileDocumentStore(dir);
    store.upsert("c", "1", Json(["id": Json("1"), "tenantId": Json("t")]));
    auto reopened = new FileDocumentStore(dir);
    assert(reopened.find("c", "1")["tenantId"].get!string == "t");
    assert(reopened.remove("c", "1"));
    assert(new FileDocumentStore(dir).count("c") == 0);

    // A batch is written once at its end, also after an error.
    try store.batch({
        store.upsert("b", "1", Json(["id": Json("1"), "tenantId": Json("t")]));
        assert(new FileDocumentStore(dir).count("b") == 0 && store.count("b") == 1);
        throw new Exception("stop");
    });
    catch (Exception) {}
    assert(new FileDocumentStore(dir).count("b") == 1);
}
