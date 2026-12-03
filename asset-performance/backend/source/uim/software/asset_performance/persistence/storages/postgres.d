/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.storages.postgres;

import dpq2;
import vibe.core.log;
import vibe.data.json;
import uim.software.asset_performance.ports.storages;
import uim.software.asset_performance.persistence.records;
import uim.software.asset_performance.persistence.mappers;

@safe:

/// PostgreSQL storage (JSONB documents). Reconnects once when the connection was lost.
/// Note: libpq calls block the vibe.d event loop; size the instance accordingly.
class PostgresDocumentStorage : IDocumentStorage {
    private string url;
    private Connection conn;

    this(string url) @trusted {
        this.url = url;
        conn = new Connection(url);
        conn.exec(postgresSchema);
    }

    string kind() const { return "postgres"; }

    Json[] list(string collection, string tenant) {
        return query("SELECT body::text FROM apm_documents WHERE collection = $1 AND tenant = $2", collection, tenant);
    }

    Json[] listAll(string collection) {
        return query("SELECT body::text FROM apm_documents WHERE collection = $1", collection);
    }

    Json get(string collection, string tenant, string id) {
        auto r = query("SELECT body::text FROM apm_documents WHERE collection = $1 AND tenant = $2 AND id = $3",
            collection, tenant, id);
        return r.length ? r[0] : Json.undefined;
    }

    void put(string collection, string tenant, string id, Json document) {
        auto rec = toRecord(collection, tenant, id, document);
        command("INSERT INTO apm_documents (collection, tenant, id, body, updated_at) VALUES ($1, $2, $3, $4::jsonb, now()) "
            ~ "ON CONFLICT (collection, tenant, id) DO UPDATE SET body = EXCLUDED.body, updated_at = now()",
            rec.collection, rec.tenant, rec.id, rec.body);
    }

    bool remove(string collection, string tenant, string id) @trusted {
        auto r = run("DELETE FROM apm_documents WHERE collection = $1 AND tenant = $2 AND id = $3 RETURNING id",
            collection, tenant, id);
        return r.length > 0;
    }

    bool ping() @trusted {
        try { run("SELECT 1"); return true; } catch (Exception) { return false; }
    }

    private Json[] query(Args...)(string sql, Args args) @trusted {
        auto ans = run(sql, args);
        Json[] r;
        foreach (i; 0 .. ans.length) {
            DocumentRecord rec;
            rec.body = ans[i][0].as!PGtext;
            r ~= toDocument(rec);
        }
        return r;
    }

    private void command(Args...)(string sql, Args args) @trusted { run(sql, args); }

    private immutable(Answer) run(Args...)(string sql, Args args) @trusted {
        QueryParams qp;
        qp.sqlCommand = sql;
        static if (Args.length) qp.argsVariadic(args);
        try {
            return conn.execParams(qp);
        } catch (ConnectionException e) {
            logWarn("postgres: connection lost (%s), reconnecting", e.msg);
            conn = new Connection(url);
            return conn.execParams(qp);
        }
    }
}
