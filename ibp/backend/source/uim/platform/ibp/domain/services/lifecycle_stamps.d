/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.services.lifecycle_stamps;

import uim.platform.ibp.domain.entities;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Facts that follow from a status change and are recorded by the system, not typed by users:
/// who approved a plan and when, who signed off an S&OP cycle, when a scenario was simulated and who
/// adopted it, who confirmed an order, when a collaboration topic was resolved.
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    immutable today = nowIso.length >= 10 ? nowIso[0 .. 10] : nowIso;
    static if (__traits(hasMember, T, "status"))
        immutable changed = item.status != before.status || before.id.length == 0;

    static if (is(T == DemandPlan) || is(T == SupplyPlan) || is(T == InventoryPlan)) {
        if (changed && item.status == PlanStatus.approved) {
            item.approvedBy = actor.username;
            item.approvedAt = nowIso;
        }
    } else static if (is(T == SopCycle)) {
        if (changed && item.status == SopStep.closed) {
            item.signedOffBy = actor.username;
            item.signedOffAt = nowIso;
        }
    } else static if (is(T == Scenario)) {
        if (changed && item.status == ScenarioStatus.simulated)
            item.simulatedAt = nowIso;
        if (changed && item.status == ScenarioStatus.adopted)
            item.adoptedBy = actor.username;
    } else static if (is(T == ResponsePlan)) {
        if (changed && (item.status == ResponseStatus.confirmed || item.status == ResponseStatus.partiallyConfirmed)) {
            item.confirmedBy = actor.username;
            if (!item.confirmedDate.length) item.confirmedDate = today;
        }
    } else static if (is(T == Workspace)) {
        if (changed && (item.status == WorkspaceStatus.agreed || item.status == WorkspaceStatus.closed)
                && !item.resolvedAt.length)
            item.resolvedAt = nowIso;
    }
}

unittest {
    Principal p;
    p.username = "pm";
    DemandPlan before, after;
    before.id = "DMP-1";
    before.status = PlanStatus.inReview;
    after = before;
    after.status = PlanStatus.approved;
    applyLifecycleStamps(after, before, p, "2026-12-03T10:00:00Z");
    assert(after.approvedBy == "pm" && after.approvedAt == "2026-12-03T10:00:00Z");

    ResponsePlan r0, r1;
    r0.id = "RSP-1";
    r1 = r0;
    r1.status = ResponseStatus.confirmed;
    applyLifecycleStamps(r1, r0, p, "2026-12-03T10:00:00Z");
    assert(r1.confirmedDate == "2026-12-03" && r1.confirmedBy == "pm");

    SopCycle c0, c1;
    c0.id = "SOP-1";
    c0.status = SopStep.executiveReview;
    c1 = c0;
    c1.status = SopStep.closed;
    applyLifecycleStamps(c1, c0, p, "2026-12-03T10:00:00Z");
    assert(c1.signedOffBy == "pm");
}
