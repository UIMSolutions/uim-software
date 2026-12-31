/// The few functions of libpq that the PostgreSQL store needs. The library is loaded at run time, so that the
/// service neither needs it for building nor for running with another storage.
module uim.platform.cve.persistence.storages.libpq;

import core.sys.posix.dlfcn : dlopen, dlsym, RTLD_NOW;
import std.string : fromStringz, strip, toStringz;

@safe:

private extern (C) nothrow @nogc @system {
    alias Handle = void*;
    __gshared {
        Handle function(const(char)*) PQconnectdb;
        void function(Handle) PQfinish;
        void function(Handle) PQreset;
        int function(Handle) PQstatus;
        char* function(Handle) PQerrorMessage;
        Handle function(Handle, const(char)*, int, const(uint)*, const(char*)*, const(int)*, const(int)*, int) PQexecParams;
        int function(Handle) PQresultStatus;
        char* function(Handle) PQresultErrorMessage;
        void function(Handle) PQclear;
        int function(Handle) PQntuples;
        char* function(Handle, int, int) PQgetvalue;
        void function(Handle, void function(void*, const(char)*), void*) PQsetNoticeProcessor;
    }
    void ignoreNotice(void*, const(char)*) {}
}

private void loadLibrary() @trusted {
    if (PQconnectdb !is null) return;
    void* library;
    foreach (name; ["libpq.so.5", "libpq.5.dylib", "libpq.so"])
        if (library is null) library = dlopen(name.toStringz, RTLD_NOW);
    if (library is null) throw new Exception("libpq is not installed (package libpq5 or libpq)");
    // PQconnectdb last: it marks the library as loaded
    static foreach (f; ["PQfinish", "PQreset", "PQstatus", "PQerrorMessage", "PQexecParams", "PQresultStatus",
            "PQresultErrorMessage", "PQclear", "PQntuples", "PQgetvalue", "PQsetNoticeProcessor", "PQconnectdb"]) {{
        auto symbol = dlsym(library, f);
        if (symbol is null) throw new Exception("libpq has no function " ~ f);
        mixin(f ~ " = cast(typeof(" ~ f ~ ")) symbol;");
    }}
}

/// One connection. Values are always sent as parameters, never as part of the statement.
final class PgConnection {
    private Handle connection;

    /// `conninfo` is a URL or a keyword string.
    this(string conninfo) @trusted {
        loadLibrary();
        connection = PQconnectdb(conninfo.toStringz);
        if (PQstatus(connection) != 0) {
            auto message = error();
            PQfinish(connection);
            connection = null;
            throw new Exception(message);
        }
        PQsetNoticeProcessor(connection, &ignoreNotice, null);
    }

    /// First column of every row. Reconnects once when the connection was lost, so statements must be repeatable.
    string[] query(string statement, const string[] parameters...) {
        try return execute(statement, parameters);
        catch (Exception e) {
            if (!reconnected) throw e;
            return execute(statement, parameters);
        }
    }

    /// True when the connection was lost and could be opened again.
    private bool reconnected() @trusted {
        if (PQstatus(connection) == 0) return false;
        PQreset(connection);
        return PQstatus(connection) == 0;
    }

    private string[] execute(string statement, const string[] parameters) @trusted {
        const(char)*[] values;
        foreach (p; parameters) values ~= p.toStringz;
        auto result = PQexecParams(connection, statement.toStringz, cast(int) values.length, null, values.ptr,
            null, null, 0);
        scope (exit) PQclear(result);
        immutable status = PQresultStatus(result);
        enum commandOk = 1, tuplesOk = 2;
        if (status != commandOk && status != tuplesOk) {
            auto message = PQresultErrorMessage(result).fromStringz.strip.idup;
            throw new Exception(message.length ? message : error());
        }
        string[] rows;
        foreach (i; 0 .. PQntuples(result)) rows ~= PQgetvalue(result, i, 0).fromStringz.idup;
        return rows;
    }

    private string error() @trusted { return PQerrorMessage(connection).fromStringz.strip.idup; }
}
