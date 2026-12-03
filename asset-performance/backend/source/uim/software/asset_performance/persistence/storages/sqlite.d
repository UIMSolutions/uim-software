/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.storages.sqlite;

import std.file : mkdirRecurse;
import std.path : dirName;
import d2sqlite3;
import vibe.data.json;
import uim.software.asset_performance.ports.storages;
import uim.software.asset_performance.persistence.records;
import uim.software.asset_performance.persistence.mappers;

@safe:

/// Embedded relational storage (SQLite, WAL mode). One table `apm_documents`.
class SqliteDocumentStorage : IDocumentStorage {
    private Database db;

    this(string path) @trusted {
        if (path != ":memory:") mkdirRecurse(dirName(path));
        db = Database(path);
        db.run("PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000;");
        db.run(sqliteSchema);
    }

    string kind() const { return "sqlite"; }

    Json[] list(string collection, string tenant) @trusted {
        auto st = db.prepare("SELECT body FROM apm_documents WHERE collection = ? AND tenant = ?");
        st.bindAll(collection, tenant);
        return rows(st);
    }

    Json[] listAll(string collection) @trusted {
        auto st = db.prepare("SELECT body FROM apm_documents WHERE collection = ?");
        st.bindAll(collection);
        return rows(st);
    }

    Json get(string collection, string tenant, string id) @trusted {
        auto st = db.prepare("SELECT body FROM apm_documents WHERE collection = ? AND tenant = ? AND id = ?");
        st.bindAll(collection, tenant, id);
        auto r = rows(st);
        return r.length ? r[0] : Json.undefined;
    }

    void put(string collection, string tenant, string id, Json document) @trusted {
        auto rec = toRecord(collection, tenant, id, document);
        auto st = db.prepare("INSERT INTO apm_documents (collection, tenant, id, body, updated_at) "
            ~ "VALUES (?, ?, ?, ?, strftime('%Y-%m-%dT%H:%M:%SZ','now')) "
            ~ "ON CONFLICT (collection, tenant, id) DO UPDATE SET body = excluded.body, updated_at = excluded.updated_at");
        st.bindAll(rec.collection, rec.tenant, rec.id, rec.body);
        st.execute();
    }

    bool remove(string collection, string tenant, string id) @trusted {
        auto st = db.prepare("DELETE FROM apm_documents WHERE collection = ? AND tenant = ? AND id = ?");
        st.bindAll(collection, tenant, id);
        st.execute();
        return db.changes() > 0;
    }

    bool ping() @trusted {
        try { db.execute("SELECT 1"); return true; } catch (Exception) { return false; }
    }

    private static Json[] rows(ref Statement st) @trusted {
        Json[] r;
        foreach (row; st.execute()) {
            DocumentRecord rec;
            rec.body = row.peek!string(0);
            r ~= toDocument(rec);
        }
        return r;
    }
}
