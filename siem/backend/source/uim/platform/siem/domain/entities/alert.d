/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.alert;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Alert raised by a correlation rule or a threat indicator sighting (or created manually). Further matching
/// events of the same rule and group extend the open alert instead of raising a new one.
struct Alert {
    enum entitySet = "alerts";
    enum collection = "siem_alerts";
    enum icon = "sap-icon://alert";

    mixin EntityKey;
    @Column string alertNumber;                           /// defaults to the key
    @Required @Column string title;
    @Column Severity severity = Severity.medium;
    @System @Column long riskScore;                       /// 0..100 from severity and asset criticality (system)
    @Ref("correlation-rules") string correlationRuleId;
    @Ref("threat-indicators") string indicatorId;
    @Column @Ref("assets") string assetId;
    string groupKey;                                      /// value of the rule's group-by attribute
    string sourceIp;
    string destinationIp;
    string username;
    string hostname;
    string mitreTactic;
    string mitreTechnique;
    @System long eventCount;                              /// correlated events (system)
    @DateTimeValue string firstSeenAt;
    @DateTimeValue string lastSeenAt;
    @Column string assignedTo;                            /// username of the analyst
    @Ref("incidents") string incidentId;                  /// set by the escalation
    @System UserId acknowledgedBy;
    @System @DateTimeValue string acknowledgedAt;
    @System UserId resolvedBy;
    @System @DateTimeValue string resolvedAt;
    @LongText string resolution;                          /// required for resolved / false positive
    @LongText string description;
    @Column AlertStatus status = AlertStatus.open;
    mixin AuditTrail;
}
