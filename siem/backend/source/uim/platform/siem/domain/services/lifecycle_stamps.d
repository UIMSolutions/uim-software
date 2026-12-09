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
/// purchasing decisions): who released a requisition or purchase order and when, who posted a goods receipt.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status"))
        immutable entered = item.status != before.status || before.id.length == 0;

    static if (is(T == PurchaseRequisition)) {
        if (entered && item.status == RequisitionStatus.released) {
            item.releasedBy = actor.username;
            item.releasedAt = nowIso;
        }
    } else static if (is(T == PurchaseOrder)) {
        if (entered && item.status == PurchaseOrderStatus.released && !item.releasedAt.length) {
            item.releasedBy = actor.username;
            item.releasedAt = nowIso;
        }
    } else static if (is(T == GoodsReceipt)) {
        if (before.id.length == 0) {
            item.postedBy = actor.username;
            item.postedAt = nowIso;
        }
    }
}

unittest {
    Principal p;
    p.username = "manager";
    PurchaseOrder before, after;
    before.id = "PO-1";
    after = before;
    after.status = PurchaseOrderStatus.released;
    applyLifecycleStamps(after, before, p, "2026-12-03T06:00:00Z");
    assert(after.releasedBy == "manager" && after.releasedAt == "2026-12-03T06:00:00Z");

    // Back to released after the last return keeps the first release.
    PurchaseOrder o0 = after, o1;
    o0.status = PurchaseOrderStatus.partiallyReceived;
    o1 = o0;
    o1.status = PurchaseOrderStatus.released;
    applyLifecycleStamps(o1, o0, p, "2026-12-04T08:00:00Z");
    assert(o1.releasedAt == "2026-12-03T06:00:00Z");

    GoodsReceipt r0, r1;
    applyLifecycleStamps(r1, r0, p, "2026-12-03T09:00:00Z");
    assert(r1.postedBy == "manager" && r1.postedAt == "2026-12-03T09:00:00Z");

    PurchaseRequisition q0, q1;
    q0.id = "PR-1";
    q1 = q0;
    applyLifecycleStamps(q1, q0, p, "2026-12-03T09:00:00Z");   // no status change
    assert(q1.releasedBy == "");
}
