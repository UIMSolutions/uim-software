/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.services.quality_gate;

import std.algorithm.searching : canFind;
import std.conv : to;
import uim.platform.alm.domain.entities;
import uim.platform.alm.domain.enumerations;

@safe:

/// Test and defect situation of a release, the input of the approval decision.
struct ReleaseReadiness {
    long testCases;            /// relevant test cases (obsolete ones excluded)
    long passed;
    long failed;
    long notExecuted;
    long blockingDefects;      /// open defects with severity high or critical
    double passRate = 0;       /// passed / testCases, 0..100
    bool ready;
    string[] blockers;         /// i18n keys of the unmet criteria (gate.*)
}

/// Release quality gate (pure domain service).
/// A release may be approved when it has test coverage, no failed test, a pass rate of at least
/// minPassRate percent and no open blocking (high / critical) defect.
struct QualityGate {
    double minPassRate = 95;

    ReleaseReadiness evaluate(const(TestCase)[] cases, const(Defect)[] defects) const pure {
        ReleaseReadiness r;
        foreach (ref c; cases) {
            if (c.status == TestCaseStatus.obsolete) continue;
            r.testCases++;
            if (c.status == TestCaseStatus.passed) r.passed++;
            else if (c.status == TestCaseStatus.failed) r.failed++;
            else r.notExecuted++;
        }
        foreach (ref d; defects)
            if (isBlocking(d)) r.blockingDefects++;

        r.passRate = r.testCases ? 100.0 * r.passed / r.testCases : 0;
        if (r.testCases == 0) r.blockers ~= "gate.noTests";
        if (r.failed > 0) r.blockers ~= "gate.failedTests";
        if (r.testCases > 0 && r.passRate < minPassRate) r.blockers ~= "gate.passRate";
        if (r.blockingDefects > 0) r.blockers ~= "gate.blockingDefects";
        r.ready = r.blockers.length == 0;
        return r;
    }

    /// Open defect that blocks a release.
    static bool isBlocking(const ref Defect d) pure nothrow {
        return (d.severity == Severity.high || d.severity == Severity.critical)
            && ![DefectStatus.fixed, DefectStatus.closed, DefectStatus.deferred].canFind(d.status);
    }
}

unittest {
    QualityGate gate;
    TestCase[] cases = [TestCase.init, TestCase.init, TestCase.init];
    foreach (ref c; cases) c.status = TestCaseStatus.passed;
    Defect[] defects;
    auto r = gate.evaluate(cases, defects);
    assert(r.ready && r.passRate == 100);

    cases[0].status = TestCaseStatus.failed;
    Defect blocker;
    blocker.severity = Severity.critical;
    r = gate.evaluate(cases, [blocker]);
    assert(!r.ready && r.failed == 1 && r.blockingDefects == 1);
    assert(r.blockers == ["gate.failedTests", "gate.passRate", "gate.blockingDefects"]);

    blocker.status = DefectStatus.fixed;
    cases[0].status = TestCaseStatus.obsolete;
    r = gate.evaluate(cases, [blocker]);
    assert(r.ready && r.testCases == 2);

    assert(gate.evaluate(null, null).blockers == ["gate.noTests"]);
}
