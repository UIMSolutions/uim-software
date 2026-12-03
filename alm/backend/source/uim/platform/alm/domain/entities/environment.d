/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.environment;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// System landscape entry (tenant, system, cluster) that deployments target.
struct Environment {
    enum entitySet = "environments";
    enum collection = "alm_environments";
    enum icon = "sap-icon://it-system";

    mixin EntityKey;
    @Required @Column string name;
    @Ref("solutions") string solutionId;
    @Column EnvironmentType environmentType = EnvironmentType.dev;
    @Column EnvironmentStatus status = EnvironmentStatus.available;
    @Column string region;
    string url;
    @LongText string purpose;
    mixin AuditTrail;
}
