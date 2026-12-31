module uim.platform.cve.persistence.storages.postgres;

import std.algorithm.mutation : reverse;
import std.algorithm.searching : canFind;
import std.conv : to;
import uim.platform.cve.domain.exceptions : unavailable;
import uim.platform.cve.persistence.records;
import uim.platform.cve.persistence.storages.libpq;
import uim.platform.cve.ports.storages;

@safe:

/// All documents as JSONB in one PostgreSQL table, see records. Statements take a few milliseconds and block the
/// service for that time; reads are served from memory.
class PostgresStore : IDocumentStore {
    private PgConnection db;

    /// url: postgresql://user:password@host:5432/database?sslmode=require
    this(string url) {
        guard({
            // An unreachable server must not stop the service for minutes.
            db = new PgConnection(url.canFind("connect_timeout=") ? url
                : url ~ (url.canFind('?') ? "&" : "?") ~ "connect_timeout=5&tcp_user_timeout=5000");
            foreach (statement; postgresSchema) db.query(statement);
        });
    }

    string kind() const { return "postgres"; }

    string[] load(string collection) {
        return rows("SELECT doc::text FROM cve_documents WHERE collection = $1", collection);
    }

    void put(string collection, string id, string document) {
        rows("INSERT INTO cve_documents (collection, id, doc) VALUES ($1, $2, $3::jsonb) "
            ~ "ON CONFLICT (collection, id) DO UPDATE SET doc = EXCLUDED.doc", collection, id, document);
    }

    void remove(string collection, string id) {
        rows("DELETE FROM cve_documents WHERE collection = $1 AND id = $2", collection, id);
    }

    void append(string log, string document) {
        rows("INSERT INTO cve_log (log, doc) VALUES ($1, $2::jsonb)", log, document);
    }

    string[] tail(string log, size_t count) {
        return rows("SELECT doc::text FROM cve_log WHERE log = $1 ORDER BY id DESC LIMIT $2::bigint", log,
            count.to!string).reverse;
    }

    private string[] rows(string statement, const string[] parameters...) {
        string[] result;
        guard({ result = db.query(statement, parameters); });
        return result;
    }

    private static void guard(scope void delegate() @safe work) {
        try work();
        catch (Exception e) throw unavailable("PostgreSQL: " ~ e.msg);
    }
}
