/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.release;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Planned or shipped version of a solution. Approval is the quality gate before production.
struct Release {
    enum entitySet = "releases";
    enum collection = "alm_releases";
    enum icon = "sap-icon://shipping-status";

    mixin EntityKey;
    @Required @Column string releaseVersion;
    @Required @Column string name;
    @Required @Column @Ref("solutions") string solutionId;
    @LongText string releaseScope;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    @Column @DateValue string plannedGoLive;
    @DateValue string actualGoLive;
    UserId approvedBy;
    mixin AuditTrail;
}
