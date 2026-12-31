/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.security.audit_log;

import std.ascii : isControl;
import vibe.core.log : logInfo, logWarn;
import uim.platform.defense.ports.services;

@safe:

/// Bounded in-memory security audit log; every event is also written to the technical log.
class MemoryAuditLog : IAuditLog {
    private AuditEvent[] events;
    private size_t capacity;

    this(size_t capacity = 2000) {
        this.capacity = capacity;
    }

    void record(AuditEvent event) {
        // User input (e.g. a user name with line breaks) must not forge log lines.
        event.actor = printable(event.actor);
        event.target = printable(event.target);
        event.detail = printable(event.detail);
        events ~= event;
        if (events.length > capacity)
            events = events[$ - capacity .. $].dup;
        if (event.success)
            logInfo("audit %s actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
        else
            logWarn("audit %s FAILED actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
    }

    private static string printable(string text) {
        import std.utf : byDchar;
        enum maxLength = 200;
        string result;
        foreach (dchar ch; text.byDchar) {
            if (result.length >= maxLength) break;
            result ~= ch < 128 && isControl(ch) ? ' ' : ch;
        }
        return result;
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
    log.record(AuditEvent("t", "default", "eve\naudit forged", "auth.login", "eve", false, ""));
    assert(log.recent("default")[0].actor == "eve audit forged");
    log.record(AuditEvent.init);
    log.record(AuditEvent.init);
    assert(log.recent("").length == 2);
}
