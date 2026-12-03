/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.services.lifecycle_stamps;

import uim.platform.ewm.domain.entities;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users:
/// who posted the goods receipt or goods issue and when, who confirmed a warehouse task (and the
/// confirmed quantity if none was entered), who counted and who posted a physical inventory.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status"))
        immutable changed = item.status != before.status || before.id.length == 0;

    static if (is(T == InboundDelivery)) {
        if (changed && item.status == InboundStatus.received) {
            item.goodsReceiptBy = actor.username;
            item.goodsReceiptAt = nowIso;
        }
    } else static if (is(T == OutboundDelivery)) {
        if (changed && item.status == OutboundStatus.goodsIssued) {
            item.goodsIssueBy = actor.username;
            item.goodsIssueAt = nowIso;
        }
    } else static if (is(T == WarehouseTask)) {
        if (changed && item.status == TaskStatus.confirmed) {
            item.confirmedBy = actor.username;
            item.confirmedAt = nowIso;
            if (item.confirmedQuantity <= 0) item.confirmedQuantity = item.quantity;
        }
    } else static if (is(T == PhysicalInventory)) {
        if (changed && item.status == CountStatus.counted) {
            item.countedBy = actor.username;
            item.countedAt = nowIso;
        }
        if (changed && item.status == CountStatus.posted) {
            item.postedBy = actor.username;
            item.postedAt = nowIso;
        }
    }
}

unittest {
    Principal p;
    p.username = "clerk";
    WarehouseTask before, after;
    before.id = "WT-1";
    before.quantity = 12;
    after = before;
    after.status = TaskStatus.confirmed;
    applyLifecycleStamps(after, before, p, "2026-12-03T10:00:00Z");
    assert(after.confirmedBy == "clerk" && after.confirmedAt == "2026-12-03T10:00:00Z");
    assert(after.confirmedQuantity == 12);

    OutboundDelivery o0, o1;
    o0.id = "OBD-1";
    o0.status = OutboundStatus.loaded;
    o1 = o0;
    o1.status = OutboundStatus.goodsIssued;
    applyLifecycleStamps(o1, o0, p, "2026-12-03T10:00:00Z");
    assert(o1.goodsIssueBy == "clerk");

    InboundDelivery i0, i1;
    i0.id = "IBD-1";
    i1 = i0;
    applyLifecycleStamps(i1, i0, p, "2026-12-03T10:00:00Z");   // no status change
    assert(i1.goodsReceiptBy == "");
}
