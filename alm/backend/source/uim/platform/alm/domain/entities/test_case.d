/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.test_case;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Individual test specification and its latest result.
struct TestCase {
    enum entitySet = "test-cases";
    enum collection = "alm_test_cases";
    enum icon = "sap-icon://inspection";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("test-plans") string planId;
    @LongText string steps;
    @LongText string expectedResult;
    @Column TestCaseStatus status = TestCaseStatus.draft;
    @Column Priority priority = Priority.medium;
    @Column bool automated;
    string requirementRef;
    string executedBy;
    @DateValue string executedAt;
    mixin AuditTrail;
}
