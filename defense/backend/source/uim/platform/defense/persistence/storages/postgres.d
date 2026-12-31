/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.storages.postgres;

import std.conv : to;
import vibe.core.connectionpool : ConnectionPool;
import vibe.data.json : Json, parseJsonString;
import uim.platform.defense.domain.exceptions : ConflictException;
import uim.platform.defense.persistence.records : postgresSchema, postgresTable;
import uim.platform.defense.persistence.storages.libpq;
import uim.platform.defense.ports.storages;

@safe:

/// PostgreSQL store: all documents in one JSONB table (see records.postgresSchema), accessed through libpq
/// with a connection pool. All values are bound as parameters.
class PostgresDocumentStore : IDocumentStore {
    private ConnectionPool!PgConnection pool;

    /// url: postgres://user:password@host:port/database?sslmode=require
    this(string url, bool createSchema = true, uint maxConnections = 8) {
        pool = new ConnectionPool!PgConnection(() @safe => new PgConnection(url), maxConnections);
        if (createSchema)
            foreach (statement; postgresSchema) exec(statement);
    }

    string kind() const { return "postgres"; }

    Json[] list(string collection, string tenantId = null) {
        enum select = "SELECT doc::text FROM " ~ postgresTable ~ " WHERE collection = $1";
        auto rows = tenantId.length ? exec(select ~ " AND tenant_id = $2 ORDER BY id", collection, tenantId)
            : exec(select ~ " ORDER BY id", collection);
        Json[] docs;
        foreach (row; rows) docs ~= parseJsonString(row);
        return docs;
    }

    Json find(string collection, string id) {
        auto rows = exec("SELECT doc::text FROM " ~ postgresTable ~ " WHERE collection = $1 AND id = $2", collection, id);
        return rows.length ? parseJsonString(rows[0]) : Json.undefined;
    }

    void upsert(string collection, string id, Json document) {
        auto tenant = "tenantId" in document;
        string tenantId = tenant !is null && tenant.type == Json.Type.string ? tenant.get!string : null;
        try {
            exec("INSERT INTO " ~ postgresTable ~ " (collection, id, tenant_id, doc) VALUES ($1, $2, $3, $4::jsonb)"
                ~ " ON CONFLICT (collection, id) DO UPDATE SET tenant_id = EXCLUDED.tenant_id, doc = EXCLUDED.doc, updated_at = now()",
                collection, id, tenantId, document.toString);
        } catch (UniqueViolation e) {
            throw new ConflictException("error.duplicateKey", [collection, id]);
        }
    }

    bool remove(string collection, string id) {
        return exec("DELETE FROM " ~ postgresTable ~ " WHERE collection = $1 AND id = $2 RETURNING id", collection, id).length > 0;
    }

    size_t count(string collection) {
        return exec("SELECT count(*) FROM " ~ postgresTable ~ " WHERE collection = $1", collection)[0].to!size_t;
    }

    bool healthy() {
        try return exec("SELECT 1").length == 1;
        catch (Exception) return false;
    }

    private string[] exec(string sql, const(string)[] params...) {
        auto connection = pool.lockConnection();
        return connection.exec(sql, params);
    }
}
