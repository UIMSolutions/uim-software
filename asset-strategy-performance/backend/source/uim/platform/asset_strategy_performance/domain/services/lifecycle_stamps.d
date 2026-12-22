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

/// Facts that follow from a status change and are recorded by the system: who released an instruction or published
/// a model and when, the next revision when a released instruction is revised, who approved an assessment and who
/// accepted a risk. `before` is T.init for new objects.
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
        } else static if (is(T == Model)) {
            if (item.status == S.published) {
                item.publishedBy = actor.username;
                item.publishedAt = nowIso;
            }
        } else static if (is(T == Assessment)) {
            if (item.status == S.approved || item.status == S.rejected) {
                item.approvedBy = actor.username;
                item.approvedAt = nowIso;
            }
            if (item.status == S.inProgress || item.status == S.completed) {
                item.approvedBy = "";
                item.approvedAt = "";
            }
        } else static if (is(T == FailureMode)) {
            if (item.status == S.accepted) {
                item.decidedBy = actor.username;
                item.decidedAt = nowIso;
            } else if (before.status == S.accepted) {
                item.decidedBy = "";
                item.decidedAt = "";
            }
        }
    }
}

unittest {
    Principal p;
    p.username = "lead";
    Instruction a, b;
    a.id = "INS-1";
    a.status = ReleaseStatus.inReview;
    b = a;
    b.status = ReleaseStatus.released;
    applyLifecycleStamps(b, a, p, "2026-12-09T06:00:00Z");
    assert(b.releasedBy == "lead" && b.releasedAt == "2026-12-09T06:00:00Z" && b.revision == "A");
    auto c = b;
    c.status = ReleaseStatus.inReview;
    applyLifecycleStamps(c, b, p, "2026-12-10T06:00:00Z");
    assert(c.revision == "B");

    Assessment s0, s1;
    s0.id = "ASM-1";
    s0.status = AssessmentStatus.completed;
    s1 = s0;
    applyLifecycleStamps(s1, s0, p, "2026-12-09T06:00:00Z");
    assert(!s1.approvedBy.length);
    s1.status = AssessmentStatus.approved;
    applyLifecycleStamps(s1, s0, p, "2026-12-09T06:00:00Z");
    assert(s1.approvedBy == "lead");

    FailureMode f0, f1;
    f0.id = "FM-1";
    f1 = f0;
    f1.status = FailureModeStatus.accepted;
    applyLifecycleStamps(f1, f0, p, "2026-12-09T06:00:00Z");
    assert(f1.decidedBy == "lead");
    auto f2 = f1;
    f2.status = FailureModeStatus.analyzed;
    applyLifecycleStamps(f2, f1, p, "2026-12-10T06:00:00Z");
    assert(!f2.decidedBy.length);

    Model m0, m1;
    m0.id = "MOD-1";
    m1 = m0;
    m1.status = ModelStatus.published;
    applyLifecycleStamps(m1, m0, p, "2026-12-09T06:00:00Z");
    assert(m1.publishedBy == "lead");
}
