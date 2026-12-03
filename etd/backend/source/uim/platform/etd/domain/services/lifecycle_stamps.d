/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.services.lifecycle_stamps;

import uim.platform.etd.domain.entities;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users:
/// when an incident was detected, contained and closed (and by whom), who picked up an alert, when an
/// event occurred. `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status"))
        immutable changed = item.status != before.status || before.id.length == 0;

    static if (is(T == Incident)) {
        if (!item.detectedAt.length)
            item.detectedAt = nowIso;
        if (changed && (item.status == IncidentStatus.contained || item.status == IncidentStatus.eradicated
                || item.status == IncidentStatus.recovered) && !item.containedAt.length)
            item.containedAt = nowIso;
        if (changed && (item.status == IncidentStatus.closed || item.status == IncidentStatus.falsePositive)) {
            item.closedAt = nowIso;
            item.closedBy = actor.username;
        }
        if (changed && item.status == IncidentStatus.investigating && before.id.length
                && (before.status == IncidentStatus.falsePositive || before.status >= IncidentStatus.contained)) {
            item.closedAt = null;   // re-opened
            item.closedBy = null;
        }
    } else static if (is(T == Alert)) {
        if (!item.raisedAt.length)
            item.raisedAt = nowIso;
        if (changed && item.status == AlertStatus.investigating && !item.acknowledgedBy.length) {
            item.acknowledgedBy = actor.username;
            if (!item.assignedTo.length) item.assignedTo = actor.username;
        }
        if (changed && (item.status == AlertStatus.closed || item.status == AlertStatus.falsePositive
                || item.status == AlertStatus.escalated) && !item.resolvedAt.length)
            item.resolvedAt = nowIso;
    } else static if (is(T == SecurityEvent)) {
        if (!item.occurredAt.length)
            item.occurredAt = nowIso;
    }
}

unittest {
    Principal p;
    p.username = "lead";
    Incident before, after;
    before.id = "INC-1";
    before.status = IncidentStatus.investigating;
    before.detectedAt = "2026-12-01T08:00:00Z";
    after = before;
    after.status = IncidentStatus.contained;
    applyLifecycleStamps(after, before, p, "2026-12-03T10:00:00Z");
    assert(after.containedAt == "2026-12-03T10:00:00Z" && after.detectedAt == "2026-12-01T08:00:00Z");

    auto closing = after;
    closing.status = IncidentStatus.eradicated;
    auto closed = closing;
    closed.status = IncidentStatus.closed;
    applyLifecycleStamps(closed, closing, p, "2026-12-04T10:00:00Z");
    assert(closed.closedBy == "lead" && closed.closedAt.length);

    Alert a, none;
    applyLifecycleStamps(a, none, p, "2026-12-03T10:00:00Z");
    assert(a.raisedAt.length);
    auto picked = a;
    a.id = "ALR-1";
    picked.id = "ALR-1";
    picked.status = AlertStatus.investigating;
    applyLifecycleStamps(picked, a, p, "2026-12-03T10:05:00Z");
    assert(picked.acknowledgedBy == "lead" && picked.assignedTo == "lead");
}
