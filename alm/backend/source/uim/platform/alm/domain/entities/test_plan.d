/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.test_plan;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Test scope and execution container of a solution (optionally for one release).
struct TestPlan {
    enum entitySet = "test-plans";
    enum collection = "alm_test_plans";
    enum icon = "sap-icon://checklist-2";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("solutions") string solutionId;
    @Column @Ref("releases") string releaseId;
    @LongText string objective;
    @Column TestPlanStatus status = TestPlanStatus.draft;
    @Column string owner;
    @DateValue string plannedStart;
    @DateValue string plannedEnd;
    mixin AuditTrail;
}
