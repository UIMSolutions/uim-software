/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.storages.libpq;

import core.time : MonoTime, msecs, seconds;
import std.conv : to;
import std.string : fromStringz, strip, toStringz;
import vibe.core.core : createFileDescriptorEvent, FileDescriptorEvent, sleep;
import uim.platform.defense.domain.exceptions : StorageUnavailableException;

/// Minimal binding of libpq (PostgreSQL 9.6 and later): only what the document store needs.
private extern (C) nothrow @nogc {
    struct PGconn;
    struct PGresult;
    PGconn* PQconnectStart(const char* conninfo);
    int PQconnectPoll(PGconn*);
    int PQstatus(const PGconn*);
    int PQsocket(const PGconn*);
    char* PQerrorMessage(const PGconn*);
    void PQfinish(PGconn*);
    int PQsendQueryParams(PGconn*, const char* command, int nParams, const uint* types, const char** values,
        const int* lengths, const int* formats, int resultFormat);
    int PQconsumeInput(PGconn*);
    int PQisBusy(PGconn*);
    PGresult* PQgetResult(PGconn*);
    int PQresultStatus(const PGresult*);
    char* PQresultErrorField(const PGresult*, int field);
    int PQntuples(const PGresult*);
    char* PQgetvalue(const PGresult*, int row, int column);
    void PQclear(PGresult*);
}

private enum { CONNECTION_OK = 0, PGRES_COMMAND_OK = 1, PGRES_TUPLES_OK = 2 }
private enum { POLLING_FAILED = 0, POLLING_READING = 1, POLLING_WRITING = 2, POLLING_OK = 3 }
private enum { DIAG_SQLSTATE = 'C', DIAG_MESSAGE = 'M' }

@safe:

/// One PostgreSQL connection. While the server works only the calling fiber waits, so other requests
/// continue. It connects on first use and again after the server closed the connection.
final class PgConnection {
    private string url;
    private PGconn* conn;
    private FileDescriptorEvent readable;

    enum connectTimeout = 10.seconds;
    enum queryTimeout = 30.seconds;

    /// url: postgres://user:password@host:port/database?sslmode=require (parsed by libpq)
    this(string url) {
        this.url = url;
    }

    /// Runs one statement with $1, $2, … parameters; returns the first column of every row.
    /// Statements must be idempotent: one that hits a connection closed by the server is repeated once.
    string[] exec(string sql, const(string)[] params...) {
        immutable reused = conn !is null;
        try {
            open();
            return run(sql, params);
        } catch (ConnectionLost e) {
            close();
            if (!reused) throw new StorageUnavailableException("postgres: " ~ e.msg);
        }
        try {
            open();
            return run(sql, params);
        } catch (ConnectionLost e) {
            close();
            throw new StorageUnavailableException("postgres: " ~ e.msg);
        }
    }

    void close() @trusted nothrow {
        readable = FileDescriptorEvent.init;
        if (conn !is null) PQfinish(conn);
        conn = null;
    }

    private void open() @trusted {
        if (conn !is null) return;
        conn = PQconnectStart(url.toStringz);
        if (conn is null) throw new ConnectionLost("out of memory");
        immutable deadline = MonoTime.currTime + connectTimeout;
        for (int state = POLLING_WRITING; state != POLLING_OK; state = PQconnectPoll(conn)) {
            if (state == POLLING_FAILED || PQsocket(conn) < 0) throw new ConnectionLost(lastError());
            if (MonoTime.currTime > deadline) throw new ConnectionLost("connection timed out");
            // The socket may change between two polls (several addresses), hence a new event each time.
            if (state == POLLING_READING) watch(PQsocket(conn)).wait(100.msecs, FileDescriptorEvent.Trigger.read);
            else sleep(2.msecs);
        }
        readable = watch(PQsocket(conn));
    }

    private string[] run(string sql, const(string)[] params) @trusted {
        auto values = new const(char)*[params.length];
        foreach (i, p; params) values[i] = p is null ? null : p.toStringz;
        if (!PQsendQueryParams(conn, sql.toStringz, cast(int) params.length, null, values.ptr, null, null, 0))
            throw new ConnectionLost(lastError());

        string[] rows;
        string state, message;
        immutable deadline = MonoTime.currTime + queryTimeout;
        while (true) {
            while (PQisBusy(conn)) {
                readable.wait(1.seconds, FileDescriptorEvent.Trigger.read);
                if (!PQconsumeInput(conn)) throw new ConnectionLost(lastError());
                if (MonoTime.currTime > deadline) {
                    close();   // the answer may still arrive, so this connection cannot be used any more
                    throw new StorageUnavailableException("postgres: no answer within " ~ queryTimeout.to!string);
                }
            }
            auto result = PQgetResult(conn);
            if (result is null) break;
            scope (exit) PQclear(result);
            immutable status = PQresultStatus(result);
            if (status == PGRES_TUPLES_OK) {
                foreach (row; 0 .. PQntuples(result))
                    rows ~= PQgetvalue(result, row, 0).fromStringz.idup;
            } else if (status != PGRES_COMMAND_OK) {
                state = PQresultErrorField(result, DIAG_SQLSTATE).fromStringz.idup;
                message = PQresultErrorField(result, DIAG_MESSAGE).fromStringz.idup;
                if (!message.length) message = lastError();
            }
        }
        if (PQstatus(conn) != CONNECTION_OK) throw new ConnectionLost(message.length ? message : lastError());
        if (state == "23505") throw new UniqueViolation(message);
        if (message.length) throw new StorageUnavailableException("postgres: " ~ message);
        return rows;
    }

    private string lastError() @trusted {
        return PQerrorMessage(conn).fromStringz.strip.idup;
    }

    /// vibe.d closes the descriptor together with the event, so it gets a duplicate.
    private static FileDescriptorEvent watch(int socket) @trusted {
        import core.sys.posix.fcntl : F_SETFD, FD_CLOEXEC, fcntl;
        import core.sys.posix.unistd : dup;
        immutable fd = dup(socket);
        if (fd < 0 || fcntl(fd, F_SETFD, FD_CLOEXEC) < 0) throw new ConnectionLost("cannot watch the connection");
        return createFileDescriptorEvent(fd, FileDescriptorEvent.Trigger.read);
    }
}

/// A unique index rejected the statement.
class UniqueViolation : Exception {
    this(string msg) pure nothrow { super(msg); }
}

private class ConnectionLost : Exception {
    this(string msg) pure nothrow { super(msg); }
}
