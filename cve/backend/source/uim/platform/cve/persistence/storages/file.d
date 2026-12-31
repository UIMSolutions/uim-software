module uim.platform.cve.persistence.storages.file;

import std.array : join;
import std.conv : octal;
import std.file : append, exists, mkdirRecurse, readText, rename, setAttributes, write;
import std.path : buildPath;
import std.string : lineSplitter;
import vibe.data.json : parseJsonString;
import uim.platform.cve.domain.exceptions : unavailable;
import uim.platform.cve.persistence.storages.memory;

@safe:

/// One JSON array per collection (<collection>.json), replaced atomically with every change, and one line per
/// entry in a log (<log>.jsonl). Readable by the service account only. A single process owns the directory.
class FileStore : MemoryStore {
    private string directory;
    private bool[string] loaded;

    this(string directory) {
        this.directory = directory;
        guard({
            if (!exists(directory)) mkdirRecurse(directory);
            () @trusted { setAttributes(directory, octal!700); }();
        });
    }

    override string kind() const { return "file"; }

    override string[] load(string collection) {
        read(collection);
        return super.load(collection);
    }

    override void put(string collection, string id, string document) {
        read(collection);
        super.put(collection, id, document);
        flush(collection);
    }

    override void remove(string collection, string id) {
        read(collection);
        super.remove(collection, id);
        flush(collection);
    }

    override void append(string log, string document) {
        auto path = buildPath(directory, log ~ ".jsonl");
        guard({
            if (!exists(path)) {
                write(path, "");
                () @trusted { setAttributes(path, octal!600); }();
            }
            .append(path, document ~ "\n");
        });
    }

    override string[] tail(string log, size_t count) {
        auto path = buildPath(directory, log ~ ".jsonl");
        string[] lines;
        guard({
            if (exists(path)) foreach (line; readText(path).lineSplitter) if (line.length) lines ~= line;
        });
        return lines.length > count ? lines[$ - count .. $] : lines;
    }

    private void read(string collection) {
        if (collection in loaded) return;
        auto path = buildPath(directory, collection ~ ".json");
        guard({
            if (exists(path)) foreach (j; parseJsonString(readText(path)).byValue)
                super.put(collection, j["id"].get!string, j.toString);
        });
        loaded[collection] = true;
    }

    private void flush(string collection) {
        auto path = buildPath(directory, collection ~ ".json");
        // After a failure the file is the truth: read it again, so that the change is not written later.
        scope (failure) {
            forget(collection);
            loaded.remove(collection);
        }
        guard({
            write(path ~ ".tmp", "[" ~ super.load(collection).join(",\n") ~ "]");
            () @trusted { setAttributes(path ~ ".tmp", octal!600); }();
            rename(path ~ ".tmp", path);
        });
    }

    private static void guard(scope void delegate() @safe work) {
        try work();
        catch (Exception e) throw unavailable("file store: " ~ e.msg);
    }
}
