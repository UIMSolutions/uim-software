/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.postgres;

import std.array : replace;
import std.string : indexOf, split, startsWith;
import std.uri : decodeComponent;
import vibe.data.json : Json, parseJsonString;
import uim.platform.asset_strategy_performance.persistence.records : postgresSchema, postgresTable;
import uim.platform.asset_strategy_performance.persistence.storages.shell;
import uim.platform.asset_strategy_performance.ports.storages;

@safe:

/// PostgreSQL store: all documents in one JSONB table (see records.postgresSchema), accessed via psql.
class PostgresDocumentStore : IDocumentStore {
    private CliRunner runner;

    /// url: postgres://user:password@host:port/database?sslmode=require
    this(string url, bool createSchema = true) {
        runner = CliRunner(["psql", "-X", "-q", "-t", "-A", "-v", "ON_ERROR_STOP=1", "-f", "-"], libpqEnv(url));
        if (createSchema)
            runner.run(postgresSchema);
    }

    string kind() const { return "postgres"; }

    Json[] list(string collection, string tenantId = null) {
        auto sql = "SELECT doc::text FROM " ~ postgresTable ~ " WHERE collection = " ~ quote(collection);
        if (tenantId.length) sql ~= " AND tenant_id = " ~ quote(tenantId);
        Json[] docs;
        foreach (line; runner.run(sql ~ " ORDER BY id;"))
            docs ~= parseJsonString(line);
        return docs;
    }

    Json find(string collection, string id) {
        auto lines = runner.run("SELECT doc::text FROM " ~ postgresTable ~ " WHERE collection = " ~ quote(collection)
                ~ " AND id = " ~ quote(id) ~ ";");
        return lines.length ? parseJsonString(lines[0]) : Json.undefined;
    }

    void upsert(string collection, string id, Json document) {
        auto tenant = "tenantId" in document;
        auto tenantSql = tenant !is null && tenant.type == Json.Type.string ? quote(tenant.get!string) : "NULL";
        runner.run("INSERT INTO " ~ postgresTable ~ " (collection, id, tenant_id, doc) VALUES ("
                ~ quote(collection) ~ ", " ~ quote(id) ~ ", " ~ tenantSql ~ ", " ~ quote(document.toString) ~ "::jsonb)"
                ~ " ON CONFLICT (collection, id) DO UPDATE SET tenant_id = EXCLUDED.tenant_id, doc = EXCLUDED.doc, updated_at = now();");
    }

    bool remove(string collection, string id) {
        auto lines = runner.run("DELETE FROM " ~ postgresTable ~ " WHERE collection = " ~ quote(collection)
                ~ " AND id = " ~ quote(id) ~ " RETURNING id;");
        return lines.length > 0;
    }

    size_t count(string collection) {
        import std.conv : to;
        auto lines = runner.run("SELECT count(*) FROM " ~ postgresTable ~ " WHERE collection = " ~ quote(collection) ~ ";");
        return lines.length ? lines[0].to!size_t : 0;
    }

    void batch(scope void delegate() @safe work) { work(); }

    bool healthy() {
        try return runner.run("SELECT 1;").length == 1;
        catch (Exception) return false;
    }
}

/// SQL string literal (standard_conforming_strings = on).
string quote(string value) pure {
    return "'" ~ value.replace("\0", "").replace("'", "''") ~ "'";
}

/// Translates a postgres:// URL into libpq environment variables (keeps secrets out of argv).
string[string] libpqEnv(string url) {
    string[string] env;
    auto rest = url;
    foreach (scheme; ["postgresql://", "postgres://"])
        if (rest.startsWith(scheme)) rest = rest[scheme.length .. $];

    string query;
    auto q = rest.indexOf('?');
    if (q >= 0) { query = rest[q + 1 .. $]; rest = rest[0 .. q]; }

    auto slash = rest.indexOf('/');
    if (slash >= 0) { env["PGDATABASE"] = decodeComponent(rest[slash + 1 .. $]); rest = rest[0 .. slash]; }

    auto at = rest.indexOf('@');
    if (at >= 0) {
        auto cred = rest[0 .. at];
        rest = rest[at + 1 .. $];
        auto colon = cred.indexOf(':');
        if (colon >= 0) {
            env["PGUSER"] = decodeComponent(cred[0 .. colon]);
            env["PGPASSWORD"] = decodeComponent(cred[colon + 1 .. $]);
        } else env["PGUSER"] = decodeComponent(cred);
    }
    auto portSep = rest.indexOf(':');
    if (portSep >= 0) { env["PGPORT"] = rest[portSep + 1 .. $]; rest = rest[0 .. portSep]; }
    if (rest.length) env["PGHOST"] = rest;

    foreach (pair; query.split("&")) {
        auto eq = pair.indexOf('=');
        if (eq > 0 && pair[0 .. eq] == "sslmode") env["PGSSLMODE"] = pair[eq + 1 .. $];
    }
    return env;
}

unittest {
    auto env = libpqEnv("postgres://u%40x:p%3Aw@db.local:5433/asp?sslmode=require");
    assert(env["PGUSER"] == "u@x" && env["PGPASSWORD"] == "p:w");
    assert(env["PGHOST"] == "db.local" && env["PGPORT"] == "5433");
    assert(env["PGDATABASE"] == "asp" && env["PGSSLMODE"] == "require");
    assert(quote("O'Brien") == "'O''Brien'");
}
