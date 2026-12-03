/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.entities.alert;

import uim.platform.alm.domain.entities.base;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.types;

@safe:

/// Operations signal from monitoring or support.
struct Alert {
    enum entitySet = "alerts";
    enum collection = "alm_alerts";
    enum icon = "sap-icon://alert";

    mixin EntityKey;
    @Required @Column string summary;
    @Ref("solutions") string solutionId;
    @Ref("environments") string environmentId;
    @Column string source;
    @Column Severity severity = Severity.medium;
    @Column AlertStatus status = AlertStatus.open;
    @LongText string details;
    @Column @DateTimeValue string raisedAt;
    UserId acknowledgedBy;
    @DateTimeValue string resolvedAt;
    mixin AuditTrail;
}
