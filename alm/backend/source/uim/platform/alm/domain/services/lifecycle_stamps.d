/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.services.lifecycle_stamps;

import uim.platform.alm.domain.entities;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users:
/// who approved a release, when a deployment started / finished, who executed a test, when an alert
/// was raised, acknowledged or resolved. `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    immutable today = nowIso.length >= 10 ? nowIso[0 .. 10] : nowIso;
    static if (__traits(hasMember, T, "status"))
        immutable changed = item.status != before.status || before.id.length == 0;

    static if (is(T == Release)) {
        if (changed && item.status == ReleaseStatus.approved)
            item.approvedBy = actor.username;
        if (changed && item.status == ReleaseStatus.deployed && !item.actualGoLive.length)
            item.actualGoLive = today;
    } else static if (is(T == Deployment)) {
        if (changed && item.status == DeploymentStatus.running) {
            if (!item.startedAt.length) item.startedAt = nowIso;
            if (!item.executedBy.length) item.executedBy = actor.username;
        }
        if (changed && (item.status == DeploymentStatus.succeeded || item.status == DeploymentStatus.failed)) {
            if (!item.startedAt.length) item.startedAt = nowIso;
            if (!item.finishedAt.length) item.finishedAt = nowIso;
        }
    } else static if (is(T == TestCase)) {
        if (changed && (item.status == TestCaseStatus.passed || item.status == TestCaseStatus.failed)) {
            item.executedBy = actor.username;
            item.executedAt = today;
        }
    } else static if (is(T == Alert)) {
        if (!item.raisedAt.length)
            item.raisedAt = nowIso;
        if (changed && item.status == AlertStatus.acknowledged && !item.acknowledgedBy.length)
            item.acknowledgedBy = actor.username;
        if (changed && (item.status == AlertStatus.resolved || item.status == AlertStatus.closed) && !item.resolvedAt.length)
            item.resolvedAt = nowIso;
    }
}

unittest {
    Principal p;
    p.username = "rm";
    Release before, after;
    before.id = "REL-1";
    before.status = ReleaseStatus.inTest;
    after = before;
    after.status = ReleaseStatus.approved;
    applyLifecycleStamps(after, before, p, "2026-12-03T10:00:00Z");
    assert(after.approvedBy == "rm");

    Deployment d0, d1;
    d0.id = "DEP-1";
    d1 = d0;
    d1.status = DeploymentStatus.running;
    applyLifecycleStamps(d1, d0, p, "2026-12-03T10:00:00Z");
    assert(d1.startedAt == "2026-12-03T10:00:00Z" && d1.executedBy == "rm");

    Alert a, none;
    applyLifecycleStamps(a, none, p, "2026-12-03T10:00:00Z");
    assert(a.raisedAt.length);
}
