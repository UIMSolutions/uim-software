/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.solution;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Business solution under lifecycle governance (scope unit of the portfolio).
struct Solution {
    enum entitySet = "solutions";
    enum collection = "alm_solutions";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Required @Column string code;
    @Required @Column string name;
    @LongText string description;
    @Column string owner;
    @Column string businessCapability;
    @Column SolutionStage status = SolutionStage.explore;
    @Column RiskLevel riskLevel = RiskLevel.moderate;
    string portfolioTag;
    mixin AuditTrail;
}
