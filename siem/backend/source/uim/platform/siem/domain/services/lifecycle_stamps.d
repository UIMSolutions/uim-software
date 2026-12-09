/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.services.lifecycle_stamps;

import uim.platform.siem.domain.entities;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users (audit trail of
/// SOC decisions): who acknowledged and resolved an alert, when an incident was contained and who closed it,
/// who enabled a correlation rule. `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status"))
        immutable entered = item.status != before.status || before.id.length == 0;
    static if (is(T == Alert)) {
        if (!entered) return;
        with (AlertStatus) {
            if (item.status == acknowledged && !item.acknowledgedAt.length) {
                item.acknowledgedBy = actor.username;
                item.acknowledgedAt = nowIso;
            }
            if (item.status == resolved || item.status == falsePositive) {
                item.resolvedBy = actor.username;
                item.resolvedAt = nowIso;
            } else if (before.status == resolved) {   // reopened
                item.resolvedBy = "";
                item.resolvedAt = "";
            }
        }
    } else static if (is(T == Incident)) {
        if (!entered) return;
        if (item.status == IncidentStatus.contained && !item.containedAt.length)
            item.containedAt = nowIso;
        if (item.status == IncidentStatus.closed) {
            item.closedBy = actor.username;
            item.closedAt = nowIso;
        }
    } else static if (is(T == CorrelationRule)) {
        if (entered && item.status == RuleStatus.enabled) {
            item.approvedBy = actor.username;
            item.approvedAt = nowIso;
        }
    }
}

unittest {
    Principal p;
    p.username = "lead";
    Alert before, after;
    before.id = "ALR-1";
    after = before;
    after.status = AlertStatus.acknowledged;
    applyLifecycleStamps(after, before, p, "2026-12-09T06:00:00Z");
    assert(after.acknowledgedBy == "lead" && after.acknowledgedAt == "2026-12-09T06:00:00Z");
    auto resolved = after;
    resolved.status = AlertStatus.resolved;
    applyLifecycleStamps(resolved, after, p, "2026-12-09T07:00:00Z");
    assert(resolved.resolvedAt == "2026-12-09T07:00:00Z");
    auto reopened = resolved;
    reopened.status = AlertStatus.investigating;
    applyLifecycleStamps(reopened, resolved, p, "2026-12-09T08:00:00Z");
    assert(reopened.resolvedAt == "" && reopened.acknowledgedAt == "2026-12-09T06:00:00Z");

    Incident i0, i1;
    i0.id = "INC-1";
    i1 = i0;
    i1.status = IncidentStatus.contained;
    applyLifecycleStamps(i1, i0, p, "2026-12-09T09:00:00Z");
    assert(i1.containedAt == "2026-12-09T09:00:00Z" && i1.closedAt == "");

    CorrelationRule r0, r1;
    r0.id = "R-1";
    r1 = r0;
    applyLifecycleStamps(r1, r0, p, "2026-12-09T09:00:00Z");   // no status change
    assert(r1.approvedBy == "");
}
