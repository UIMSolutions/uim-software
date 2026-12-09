/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.services.lifecycle_stamps;

import neko.services.mes.domain.entities;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users (electronic
/// batch record): who released the order and when production actually started and ended, who started and
/// completed an operation, who posted a confirmation or consumption, who recorded an inspection result and
/// who took the usage decision, who released a batch, who dispositioned and closed a nonconformance.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status"))
        immutable entered = item.status != before.status || before.id.length == 0;

    static if (is(T == ProductionOrder)) {
        if (entered && item.status == OrderStatus.released) {
            item.releasedBy = actor.username;
            item.releasedAt = nowIso;
        }
        if (entered && item.status == OrderStatus.inProcess && !item.actualStart.length)
            item.actualStart = nowIso;
        if (entered && item.status == OrderStatus.completed)
            item.actualEnd = nowIso;
    } else static if (is(T == Operation)) {
        if (entered && item.status == OperationStatus.active && !item.startedAt.length) {
            item.startedBy = actor.username;
            item.startedAt = nowIso;
        }
        if (entered && item.status == OperationStatus.completed) {
            item.completedBy = actor.username;
            item.completedAt = nowIso;
        }
    } else static if (is(T == ProductionConfirmation) || is(T == MaterialConsumption)) {
        if (before.id.length == 0) {
            item.postedBy = actor.username;
            item.postedAt = nowIso;
        }
    } else static if (is(T == Batch)) {
        if (entered && item.status == BatchStatus.released) {
            item.releasedBy = actor.username;
            item.releasedAt = nowIso;
        }
    } else static if (is(T == QualityInspection)) {
        if (entered && item.status == InspectionStatus.recorded) {
            item.inspectedBy = actor.username;
            item.inspectedAt = nowIso;
        }
        if (entered && (item.status == InspectionStatus.accepted || item.status == InspectionStatus.rejected)) {
            item.decisionBy = actor.username;
            item.decisionAt = nowIso;
        }
    } else static if (is(T == Nonconformance)) {
        if (entered && item.status == NonconformanceStatus.dispositioned) {
            item.dispositionBy = actor.username;
            item.dispositionAt = nowIso;
        }
        if (entered && item.status == NonconformanceStatus.closed) {
            item.closedBy = actor.username;
            item.closedAt = nowIso;
        }
    }
}

unittest {
    Principal p;
    p.username = "supervisor";
    ProductionOrder before, after;
    before.id = "PO-1";
    after = before;
    after.status = OrderStatus.released;
    applyLifecycleStamps(after, before, p, "2026-12-03T06:00:00Z");
    assert(after.releasedBy == "supervisor" && after.releasedAt == "2026-12-03T06:00:00Z");

    Operation o0, o1;
    o0.id = "OP-1";
    o0.status = OperationStatus.onHold;
    o0.startedAt = "2026-12-03T06:10:00Z";
    o1 = o0;
    o1.status = OperationStatus.active;            // resume keeps the first start
    applyLifecycleStamps(o1, o0, p, "2026-12-03T08:00:00Z");
    assert(o1.startedAt == "2026-12-03T06:10:00Z");

    ProductionConfirmation c0, c1;
    applyLifecycleStamps(c1, c0, p, "2026-12-03T09:00:00Z");
    assert(c1.postedBy == "supervisor");

    QualityInspection q0, q1;
    q0.id = "QI-1";
    q1 = q0;
    applyLifecycleStamps(q1, q0, p, "2026-12-03T09:00:00Z");   // no status change
    assert(q1.inspectedBy == "");
}
