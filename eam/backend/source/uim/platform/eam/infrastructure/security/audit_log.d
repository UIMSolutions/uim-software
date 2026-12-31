/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.security.audit_log;

import vibe.core.log : logInfo, logWarn;
import uim.platform.eam.ports.services;

@safe:

/// Bounded in-memory security audit log (ring buffer); every event is also written to the technical log.
class MemoryAuditLog : IAuditLog {
    private AuditEvent[] ring;
    private size_t next;      /// slot of the next event
    private size_t capacity;

    this(size_t capacity = 2000) {
        this.capacity = capacity ? capacity : 1;
    }

    void record(AuditEvent event) {
        // Names come from unauthenticated input: line breaks must not forge log lines.
        event.actor = singleLine(event.actor);
        event.target = singleLine(event.target);
        event.detail = singleLine(event.detail);
        if (ring.length < capacity) ring ~= event;
        else ring[next] = event;
        next = (next + 1) % capacity;
        if (event.success)
            logInfo("audit %s actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
        else
            logWarn("audit %s FAILED actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
    }

    /// Newest first.
    AuditEvent[] recent(string tenantId, size_t max = 200, bool withUnassigned = false) {
        AuditEvent[] result;
        foreach (i; 0 .. ring.length) {
            if (result.length >= max) break;
            auto e = ring[(next + ring.length - 1 - i) % ring.length];
            if (e.tenantId == tenantId || (withUnassigned && !e.tenantId.length))
                result ~= e;
        }
        return result;
    }

    /// Control characters become spaces; very long values are cut.
    private static string singleLine(string s) pure {
        import std.algorithm.searching : any;
        import std.array : array;
        import std.ascii : isControl;
        import std.algorithm.iteration : map;
        import std.conv : to;
        import std.range : take;
        import std.utf : byDchar;
        if (s.length <= 200 && !s.any!(ch => isControl(ch))) return s;
        return s.byDchar.take(200).map!(ch => ch < 0x80 && isControl(ch) ? dchar(' ') : ch).array.to!string;
    }
}

unittest {
    auto log = new MemoryAuditLog(3);
    foreach (name; ["a", "b", "c", "d"])
        log.record(AuditEvent("", "t1", name, "x", name, true, ""));
    auto r = log.recent("t1");
    assert(r.length == 3 && r[0].actor == "d" && r[2].actor == "b");
    log.record(AuditEvent("", "", "eve\nforged", "x", "", true, ""));
    assert(log.recent("t1").length == 2);                    // unassigned events stay hidden …
    assert(log.recent("t1", 10, true)[0].actor == "eve forged");   // … unless requested
    assert(log.recent("t2").length == 0);
}
