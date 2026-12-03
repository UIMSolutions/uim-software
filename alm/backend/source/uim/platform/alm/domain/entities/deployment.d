/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.deployment;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Rollout of a release to an environment.
struct Deployment {
    enum entitySet = "deployments";
    enum collection = "alm_deployments";
    enum icon = "sap-icon://upload-to-cloud";

    mixin EntityKey;
    @Required @Column @Ref("releases") string releaseId;
    @Required @Column @Ref("environments") string environmentId;
    @Column DeploymentStatus status = DeploymentStatus.scheduled;
    @Column @DateTimeValue string startedAt;
    @DateTimeValue string finishedAt;
    @Column string executedBy;
    string logUrl;
    @LongText string notes;
    mixin AuditTrail;
}
