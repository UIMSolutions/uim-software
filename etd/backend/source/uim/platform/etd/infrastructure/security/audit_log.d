/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.security.audit_log;

import vibe.core.log : logInfo, logWarn;
import uim.platform.etd.ports.services;

@safe:

/// Bounded in-memory security audit log; every event is also written to the technical log.
class MemoryAuditLog : IAuditLog {
    private AuditEvent[] events;
    private size_t capacity;

    this(size_t capacity = 2000) {
        this.capacity = capacity;
    }

    void record(AuditEvent event) {
        // actor and target may be typed by an anonymous caller (failed sign-in)
        event.actor = clean(event.actor);
        event.target = clean(event.target);
        event.detail = clean(event.detail);
        events ~= event;
        if (events.length > capacity)
            events = events[$ - capacity .. $].dup;
        if (event.success)
            logInfo("audit %s actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
        else
            logWarn("audit %s FAILED actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
    }

    /// Removes line breaks and other control characters (forged log lines) and limits the length.
    private static string clean(string text) {
        import std.array : appender;
        import std.uni : isControl;
        import std.utf : byDchar;

        auto result = appender!string;
        size_t n;
        foreach (dchar ch; text.byDchar) {
            if (++n > 200) break;
            result.put(ch.isControl ? ' ' : ch);
        }
        return result[];
    }

    AuditEvent[] recent(string tenantId, size_t max = 200) {
        AuditEvent[] result;
        foreach_reverse (e; events) {
            if (result.length >= max) break;
            if (!tenantId.length || e.tenantId == tenantId || e.tenantId.length == 0)
                result ~= e;
        }
        return result;
    }
}

unittest {
    auto log = new MemoryAuditLog(2);
    log.record(AuditEvent("", "", "eve\naudit login actor=admin", "auth.login", "", false, ""));
    assert(log.recent("")[0].actor == "eve audit login actor=admin");
}
