/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.alert;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Finding raised by a detection rule or a threat indicator match; triaged by an analyst and either
/// dismissed (false positive), closed or escalated into an incident.
struct Alert {
    enum entitySet = "alerts";
    enum collection = "etd_alerts";
    enum icon = "sap-icon://alert";

    mixin EntityKey;
    @Required @Column string summary;
    @Ref("detection-rules") string ruleId;
    @Ref("threat-indicators") string indicatorId;
    @Ref("log-sources") string logSourceId;
    @Ref("incidents") string incidentId;
    @Column Severity severity = Severity.medium;
    @Column AlertStatus status = AlertStatus.open;
    @Column string assignedTo;
    long eventCount = 1;
    @LongText string details;
    @Column @DateTimeValue string raisedAt;
    UserId acknowledgedBy;
    @DateTimeValue string resolvedAt;
    mixin AuditTrail;
}
