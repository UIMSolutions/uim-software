/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.services.lifecycle_stamps;

import uim.platform.gtt.domain.entities;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Facts that follow from a status change made by a user and are recorded by the system unless they are already
/// known: departure and arrival times, delivery dates, start and end of a process, who activated a model.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "status")) {
        if (item.status == before.status && before.id.length) return;
        immutable today = nowIso.length >= 10 ? nowIso[0 .. 10] : "";
        static void stamp(ref string field, string value) {
            if (!field.length) field = value;
        }
        static if (is(T == Shipment)) {
            if (item.status == ShipmentStatus.inTransit) stamp(item.actualDeparture, nowIso);
            if (item.status == ShipmentStatus.delivered) stamp(item.actualArrival, nowIso);
        } else static if (is(T == Delivery)) {
            if (item.status == DeliveryStatus.received || item.status == DeliveryStatus.confirmed)
                stamp(item.actualDate, today);
        } else static if (is(T == PurchaseOrder)) {
            if (item.status == PurchaseOrderStatus.received) stamp(item.actualDeliveryDate, today);
        } else static if (is(T == SalesOrder)) {
            if (item.status == SalesOrderStatus.delivered) stamp(item.actualDeliveryDate, today);
        } else static if (is(T == TrackedProcess)) {
            if (item.status == ProcessStatus.inProgress) stamp(item.startDate, nowIso);
            if (item.status == ProcessStatus.completed) stamp(item.endDate, nowIso);
        } else static if (is(T == TrackingModel)) {
            if (item.status == ModelStatus.active) {
                item.activatedBy = actor.username;
                item.activatedAt = nowIso;
            }
        }
    }
}

unittest {
    Principal p;
    p.username = "lead";
    Shipment a, b;
    a.id = "S1";
    b = a;
    b.status = ShipmentStatus.inTransit;
    applyLifecycleStamps(b, a, p, "2026-12-09T06:00:00Z");
    assert(b.actualDeparture == "2026-12-09T06:00:00Z" && !b.actualArrival.length);
    auto c = b;
    c.status = ShipmentStatus.delivered;
    c.actualArrival = "2026-12-10T08:00:00Z";           // a known fact is kept
    applyLifecycleStamps(c, b, p, "2026-12-11T06:00:00Z");
    assert(c.actualArrival == "2026-12-10T08:00:00Z");

    TrackingModel m0, m1;
    m0.id = "M1";
    m1 = m0;
    applyLifecycleStamps(m1, m0, p, "2026-12-09T06:00:00Z");
    assert(!m1.activatedBy.length);
    m1.status = ModelStatus.active;
    applyLifecycleStamps(m1, m0, p, "2026-12-09T06:00:00Z");
    assert(m1.activatedBy == "lead");
}
