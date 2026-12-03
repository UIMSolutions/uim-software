/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.services.goods_issue_gate;

import uim.platform.ewm.domain.entities;
import uim.platform.ewm.domain.enumerations;

@safe:

/// Goods issue situation of an outbound delivery, the input of the supervisor's goods issue posting.
struct GoodsIssueReadiness {
    long tasks;                /// warehouse tasks of the delivery (cancelled ones excluded)
    long openTasks;            /// not yet confirmed
    double requested = 0;
    double picked = 0;
    double pickedPercent = 0;
    long handlingUnits;        /// handling units packed for the delivery
    long unpackedHandlingUnits; /// handling units still in status created
    bool ready;
    string[] blockers;         /// i18n keys of the unmet criteria (gate.*)
    string[] warnings;         /// i18n keys of risks that do not block the posting (gate.*)
}

/// Goods issue gate (pure domain service).
/// A delivery may post goods issue when all its warehouse tasks are confirmed and the requested quantity is
/// picked completely (or, with allowPartial, at least partly). A partial pick and a delivery without handling
/// units are reported as warnings.
struct GoodsIssueGate {
    bool allowPartial;

    GoodsIssueReadiness evaluate(const ref OutboundDelivery delivery, const(WarehouseTask)[] tasks,
        const(HandlingUnit)[] handlingUnits) const pure {
        GoodsIssueReadiness r;
        r.requested = delivery.requestedQuantity;
        r.picked = delivery.pickedQuantity;
        r.pickedPercent = r.requested > 0 ? 100.0 * r.picked / r.requested : 0;
        foreach (ref t; tasks) {
            if (t.status == TaskStatus.cancelled) continue;
            r.tasks++;
            if (t.status != TaskStatus.confirmed) r.openTasks++;
        }
        foreach (ref hu; handlingUnits) {
            r.handlingUnits++;
            if (hu.status == HandlingUnitStatus.created) r.unpackedHandlingUnits++;
        }

        if (r.openTasks > 0) r.blockers ~= "gate.openTasks";
        if (r.picked <= 0) r.blockers ~= "gate.notPicked";
        else if (r.picked < r.requested) {
            if (allowPartial) r.warnings ~= "gate.partialPick";
            else r.blockers ~= "gate.underPicked";
        }
        if (r.unpackedHandlingUnits > 0) r.blockers ~= "gate.unpackedHandlingUnits";
        if (r.handlingUnits == 0) r.warnings ~= "gate.noHandlingUnits";
        r.ready = r.blockers.length == 0;
        return r;
    }
}

unittest {
    GoodsIssueGate gate;
    OutboundDelivery d;
    d.requestedQuantity = 100;
    d.pickedQuantity = 100;
    WarehouseTask t1, t2;
    t1.status = TaskStatus.confirmed;
    t2.status = TaskStatus.cancelled;
    HandlingUnit hu;
    hu.status = HandlingUnitStatus.packed;
    auto r = gate.evaluate(d, [t1, t2], [hu]);
    assert(r.ready && r.tasks == 1 && r.pickedPercent == 100 && r.warnings.length == 0);

    d.pickedQuantity = 60;
    t2.status = TaskStatus.open;
    hu.status = HandlingUnitStatus.created;
    r = gate.evaluate(d, [t1, t2], [hu]);
    assert(!r.ready && r.blockers == ["gate.openTasks", "gate.underPicked", "gate.unpackedHandlingUnits"]);

    gate.allowPartial = true;
    r = gate.evaluate(d, [t1], null);
    assert(r.ready && r.warnings == ["gate.partialPick", "gate.noHandlingUnits"]);

    d.pickedQuantity = 0;
    assert(gate.evaluate(d, null, null).blockers == ["gate.notPicked"]);
}
