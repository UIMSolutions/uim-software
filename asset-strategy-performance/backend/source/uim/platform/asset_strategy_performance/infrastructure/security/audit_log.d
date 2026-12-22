/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.security.audit_log;

import vibe.core.log : logInfo, logWarn;
import uim.platform.asset_strategy_performance.ports.services;

@safe:

/// Bounded in-memory security audit log; every event is also written to the technical log.
class MemoryAuditLog : IAuditLog {
    private AuditEvent[] events;
    private size_t capacity;

    this(size_t capacity = 2000) {
        this.capacity = capacity;
    }

    void record(AuditEvent event) {
        events ~= event;
        if (events.length > capacity)
            events = events[$ - capacity .. $].dup;
        if (event.success)
            logInfo("audit %s actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
        else
            logWarn("audit %s FAILED actor=%s target=%s %s", event.action, event.actor, event.target, event.detail);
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
