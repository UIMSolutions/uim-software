module uim.platform.cve.persistence.repositories.audit_log;

import vibe.core.log : logError, logInfo;
import uim.platform.cve.domain.entities : AuditEntry;
import uim.platform.cve.persistence.mappers;
import uim.platform.cve.ports.services;
import uim.platform.cve.ports.storages;

@safe:

/// Append-only security log. The newest entries are kept in memory for display.
/// Values are JSON-encoded, so user input cannot forge lines.
class AuditLog : IAuditLog {
    private enum size_t capacity = 1000;
    private enum log = "audit";
    private IDocumentStore store;
    private IClock clock;
    private AuditEntry[] entries;

    this(IDocumentStore store, IClock clock) {
        this.store = store;
        this.clock = clock;
        foreach (line; store.tail(log, capacity))
            // A line cut off by a crash must not prevent the start.
            try keep(fromDocument!AuditEntry(line)); catch (Exception) continue;
    }

    void record(string actor, string action, string target, bool success = true) {
        auto e = AuditEntry(clock.iso, clip(actor), action, clip(target), success);
        keep(e);
        auto line = toDocument(e);
        logInfo("audit %s", line);
        // The action itself is done: a failing log store is reported, but does not turn it into an error.
        try store.append(log, line);
        catch (Exception e2) logError("audit entry not stored: %s", e2.msg);
    }

    AuditEntry[] recent() {
        AuditEntry[] result;
        foreach_reverse (e; entries) result ~= e;
        return result;
    }

    /// Names of failed sign-ins are arbitrary input: bounded, and without the character PostgreSQL cannot store.
    private static string clip(string s) {
        import std.array : array;
        import std.algorithm.iteration : filter;
        import std.conv : to;
        import std.range : take;
        return s.filter!(c => c != 0).take(200).array.to!string;
    }

    private void keep(AuditEntry e) {
        entries ~= e;
        if (entries.length > 2 * capacity) entries = entries[$ - capacity .. $].dup;
    }
}
