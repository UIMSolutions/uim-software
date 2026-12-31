/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.blobs;

import uim.platform.asset_strategy_performance.domain.exceptions : StorageUnavailableException;
import uim.platform.asset_strategy_performance.ports.storages : IBlobStore;

@safe:

/// True for keys and tenant ids that are safe as a single path segment: 1..128 characters out of
/// [A-Za-z0-9_-] (no dots, separators or other characters that could leave the storage directory).
bool isSafeBlobSegment(string s) pure nothrow {
    import std.ascii : isAlphaNum;

    if (s.length == 0 || s.length > 128) return false;
    foreach (ch; s)
        if (!(ch.isAlphaNum || ch == '_' || ch == '-')) return false;
    return true;
}

private void checkSegments(string tenantId, string key) pure {
    if (!isSafeBlobSegment(tenantId) || !isSafeBlobSegment(key))
        throw new StorageUnavailableException("invalid blob key");
}

/// Volatile blob store for development and tests.
class MemoryBlobStore : IBlobStore {
    private immutable(ubyte)[][string][string] blobs;   // tenant → key → content

    string kind() const { return "memory"; }

    void put(string tenantId, string key, const(ubyte)[] content) {
        checkSegments(tenantId, key);
        blobs[tenantId][key] = content.idup;
    }

    immutable(ubyte)[] get(string tenantId, string key) {
        checkSegments(tenantId, key);
        if (auto t = tenantId in blobs)
            if (auto b = key in *t)
                return *b;
        throw new StorageUnavailableException("blob " ~ key ~ " not found");
    }

    bool remove(string tenantId, string key) {
        checkSegments(tenantId, key);
        if (auto t = tenantId in blobs)
            return (*t).remove(key);
        return false;
    }

    size_t purgeTenant(string tenantId) {
        if (auto t = tenantId in blobs) {
            auto n = t.length;
            blobs.remove(tenantId);
            return n;
        }
        return 0;
    }

    bool healthy() { return true; }
}

/// Durable blob store on the local filesystem: <root>/<tenant>/<key>. Writes go to a temp file that is renamed
/// into place, so readers never see partial content. Only generated ids are accepted as segments.
class FileSystemBlobStore : IBlobStore {
    private string root;

    this(string root) @trusted {
        import std.file : exists, mkdirRecurse;

        this.root = root;
        if (!exists(root)) mkdirRecurse(root);
    }

    string kind() const { return "filesystem"; }

    void put(string tenantId, string key, const(ubyte)[] content) @trusted {
        import std.file : exists, mkdirRecurse, rename, write;
        import std.path : buildPath;

        checkSegments(tenantId, key);
        auto dir = buildPath(root, tenantId);
        try {
            if (!exists(dir)) mkdirRecurse(dir);
            auto target = buildPath(dir, key);
            auto temp = target ~ ".part";
            write(temp, content);
            rename(temp, target);
        } catch (Exception e) {
            throw new StorageUnavailableException(e.msg);
        }
    }

    immutable(ubyte)[] get(string tenantId, string key) @trusted {
        import std.file : exists, read;
        import std.path : buildPath;

        checkSegments(tenantId, key);
        auto path = buildPath(root, tenantId, key);
        if (!exists(path))
            throw new StorageUnavailableException("blob " ~ key ~ " not found");
        try
            return cast(immutable(ubyte)[]) read(path);
        catch (Exception e)
            throw new StorageUnavailableException(e.msg);
    }

    bool remove(string tenantId, string key) @trusted {
        import std.file : exists, remove;
        import std.path : buildPath;

        checkSegments(tenantId, key);
        auto path = buildPath(root, tenantId, key);
        if (!exists(path)) return false;
        remove(path);
        return true;
    }

    size_t purgeTenant(string tenantId) @trusted {
        import std.file : SpanMode, dirEntries, exists, rmdirRecurse;
        import std.path : buildPath;

        if (!isSafeBlobSegment(tenantId)) return 0;
        auto dir = buildPath(root, tenantId);
        if (!exists(dir)) return 0;
        size_t n;
        foreach (e; dirEntries(dir, SpanMode.shallow)) n++;
        rmdirRecurse(dir);
        return n;
    }

    bool healthy() @trusted {
        import std.file : exists, isDir;

        return exists(root) && isDir(root);
    }
}

unittest {
    assert(isSafeBlobSegment("files-12") && isSafeBlobSegment("default"));
    assert(!isSafeBlobSegment("..") && !isSafeBlobSegment("a/b") && !isSafeBlobSegment("") && !isSafeBlobSegment("a.b"));

    auto m = new MemoryBlobStore;
    m.put("t1", "f1", [1, 2, 3]);
    assert(m.get("t1", "f1") == [1, 2, 3]);
    bool failed;
    try m.get("t2", "f1"); catch (StorageUnavailableException) failed = true;
    assert(failed);   // tenant isolation
    failed = false;
    try m.put("t1", "../x", [1]); catch (StorageUnavailableException) failed = true;
    assert(failed);
    assert(m.purgeTenant("t1") == 1 && !m.remove("t1", "f1"));
}

unittest {
    import std.file : exists, rmdirRecurse, tempDir;
    import std.path : buildPath;
    import std.conv : to;
    import std.process : thisProcessID;

    auto root = (() @trusted => buildPath(tempDir, "asp-blob-test-" ~ thisProcessID.to!string))();
    scope (exit) () @trusted { if (exists(root)) rmdirRecurse(root); }();
    auto fs = new FileSystemBlobStore(root);
    assert(fs.healthy);
    fs.put("t1", "f1", cast(const(ubyte)[]) "hello");
    assert(cast(string) fs.get("t1", "f1") == "hello");
    fs.put("t1", "f1", cast(const(ubyte)[]) "replaced");
    assert(cast(string) fs.get("t1", "f1") == "replaced");
    assert(fs.remove("t1", "f1") && !fs.remove("t1", "f1"));
    fs.put("t1", "f2", [0]);
    assert(fs.purgeTenant("t1") == 1);
}
