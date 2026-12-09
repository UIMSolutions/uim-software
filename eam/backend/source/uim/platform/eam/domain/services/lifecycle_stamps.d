/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.services.lifecycle_stamps;

import uim.platform.eam.domain.entities;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users (audit trail of
/// maintenance decisions): who released an order and when, who completed it technically.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (is(T == MaintenanceOrder)) {
        immutable entered = item.status != before.status || before.id.length == 0;
        if (entered && item.status == OrderStatus.released && !item.releasedAt.length) {
            item.releasedBy = actor.username;
            item.releasedAt = nowIso;
        }
        if (entered && item.status == OrderStatus.completed) {
            item.completedBy = actor.username;
            item.completedAt = nowIso;
        }
        if (entered && item.status == OrderStatus.inProgress && before.status == OrderStatus.completed) {
            // reopened: the technical completion no longer applies
            item.completedBy = "";
            item.completedAt = "";
        }
    }
}

unittest {
    Principal p;
    p.username = "supervisor";
    MaintenanceOrder before, after;
    before.id = "MO-1";
    after = before;
    after.status = OrderStatus.released;
    applyLifecycleStamps(after, before, p, "2026-12-03T06:00:00Z");
    assert(after.releasedBy == "supervisor" && after.releasedAt == "2026-12-03T06:00:00Z");

    // Sent back to planning and released again keeps the first release.
    MaintenanceOrder o0 = after, o1;
    o0.status = OrderStatus.created;
    o1 = o0;
    o1.status = OrderStatus.released;
    applyLifecycleStamps(o1, o0, p, "2026-12-04T08:00:00Z");
    assert(o1.releasedAt == "2026-12-03T06:00:00Z");

    MaintenanceOrder c0 = o1, c1;
    c0.status = OrderStatus.inProgress;
    c1 = c0;
    c1.status = OrderStatus.completed;
    applyLifecycleStamps(c1, c0, p, "2026-12-05T09:00:00Z");
    assert(c1.completedBy == "supervisor");
    MaintenanceOrder r = c1;
    r.status = OrderStatus.inProgress;
    applyLifecycleStamps(r, c1, p, "2026-12-05T10:00:00Z");
    assert(r.completedAt == "");
}
