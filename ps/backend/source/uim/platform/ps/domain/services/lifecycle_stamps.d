/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.services.lifecycle_stamps;

import uim.platform.ps.domain.entities;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system: who released a project or budget and
/// when, and the actual start and finish dates that were not entered. `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status")) {
        alias S = typeof(T.status);
        if (item.status == before.status && before.id.length) return;

        static if (__traits(hasMember, T, "releasedBy")) {
            // unlocking is not another release
            if (item.status == S.released && !item.releasedAt.length) {
                item.releasedBy = actor.username;
                item.releasedAt = nowIso;
            }
            if (item.status == S.init) {
                item.releasedBy = "";
                item.releasedAt = "";
            }
        }
        static if (__traits(hasMember, T, "actualStartDate")) {
            immutable today = nowIso.length >= 10 ? nowIso[0 .. 10] : "";
            if (item.status == S.released && !item.actualStartDate.length)
                item.actualStartDate = today;
            static if (is(S == ActivityStatus))
                immutable finished = item.status == S.confirmed;
            else
                immutable finished = item.status == S.technically_completed;
            if (finished && !item.actualFinishDate.length)
                item.actualFinishDate = today;
            if (item.status == S.released && before.id.length && item.actualFinishDate == before.actualFinishDate
                    && before.status != S.created)
                item.actualFinishDate = "";                  // reopened
        }
    }
}

unittest {
    Principal p;
    p.username = "lead";
    Project a, b;
    a.id = "PRJ-1";
    b = a;
    b.status = ProjectStatus.released;
    applyLifecycleStamps(b, a, p, "2026-12-09T06:00:00Z");
    assert(b.releasedBy == "lead" && b.releasedAt == "2026-12-09T06:00:00Z" && b.actualStartDate == "2026-12-09");
    auto c = b;
    c.status = ProjectStatus.technically_completed;
    applyLifecycleStamps(c, b, p, "2026-12-20T06:00:00Z");
    assert(c.actualFinishDate == "2026-12-20");
    auto d = c;
    d.status = ProjectStatus.released;
    applyLifecycleStamps(d, c, p, "2026-12-21T06:00:00Z");
    assert(!d.actualFinishDate.length && d.releasedAt == b.releasedAt);

    NetworkActivity x, y;
    x.id = "ACT-1";
    x.status = ActivityStatus.released;
    y = x;
    y.status = ActivityStatus.confirmed;
    applyLifecycleStamps(y, x, p, "2026-12-10T06:00:00Z");
    assert(y.actualFinishDate == "2026-12-10");
}
