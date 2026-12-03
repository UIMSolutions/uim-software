/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.defect;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Problem found in a test or in operations.
struct Defect {
    enum entitySet = "defects";
    enum collection = "alm_defects";
    enum icon = "sap-icon://quality-issue";

    mixin EntityKey;
    @Required @Column string title;
    @Required @Column @Ref("solutions") string solutionId;
    @Ref("test-cases") string testCaseId;
    @Ref("environments") string environmentId;
    @LongText string description;
    @Column Severity severity = Severity.medium;
    @Column DefectStatus status = DefectStatus.new_;
    @Column string assignedTo;
    @LongText string rootCause;
    mixin AuditTrail;
}
