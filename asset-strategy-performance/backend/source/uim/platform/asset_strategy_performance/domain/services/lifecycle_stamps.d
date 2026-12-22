/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.services.lifecycle_stamps;

import uim.platform.asset_strategy_performance.domain.entities;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.services.asp_engine : AspEngine;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system: who released an object and when, the
/// next revision when a released object is revised, who decided a change request, when it was implemented and when a
/// collaboration was resolved. `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status")) {
        alias S = typeof(T.status);
        if (item.status == before.status && before.id.length) return;
        static if (__traits(hasMember, T, "releasedBy")) {
            if (item.status == S.released) {
                item.releasedBy = actor.username;
                item.releasedAt = nowIso;
            }
            if (before.status == S.released && item.status == S.inReview)
                item.revision = AspEngine.nextRevision(before.revision);
        } else static if (is(T == ChangeRequest)) {
            if (item.status == S.approved || item.status == S.rejected) {
                item.decidedBy = actor.username;
                item.decidedAt = nowIso;
            }
            if (item.status == S.implemented && !item.implementedAt.length) item.implementedAt = nowIso;
        } else static if (is(T == Collaboration)) {
            if (item.status == S.resolved) item.resolvedAt = nowIso;
            if (item.status == S.inProgress || item.status == S.open) item.resolvedAt = "";
        }
    }
}

unittest {
    Principal p;
    p.username = "lead";
    BillOfMaterial a, b;
    a.id = "BOM-1";
    a.status = ReleaseStatus.inReview;
    b = a;
    b.status = ReleaseStatus.released;
    applyLifecycleStamps(b, a, p, "2026-12-09T06:00:00Z");
    assert(b.releasedBy == "lead" && b.releasedAt == "2026-12-09T06:00:00Z" && b.revision == "A");
    auto c = b;
    c.status = ReleaseStatus.inReview;
    applyLifecycleStamps(c, b, p, "2026-12-10T06:00:00Z");
    assert(c.revision == "B");

    ChangeRequest r0, r1;
    r0.id = "ECR-1";
    r0.status = ChangeStatus.inReview;
    r1 = r0;
    applyLifecycleStamps(r1, r0, p, "2026-12-09T06:00:00Z");
    assert(!r1.decidedBy.length);
    r1.status = ChangeStatus.approved;
    applyLifecycleStamps(r1, r0, p, "2026-12-09T06:00:00Z");
    assert(r1.decidedBy == "lead");

    Collaboration k0, k1;
    k0.id = "COL-1";
    k1 = k0;
    k1.status = CollaborationStatus.resolved;
    applyLifecycleStamps(k1, k0, p, "2026-12-09T06:00:00Z");
    assert(k1.resolvedAt.length);
}
