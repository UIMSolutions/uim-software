/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.security_event;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Normalized log entry of a log source. New events are correlated against the active detection rules
/// and threat indicators; a match raises an alert.
struct SecurityEvent {
    enum entitySet = "security-events";
    enum collection = "etd_security_events";
    enum icon = "sap-icon://activity-items";

    mixin EntityKey;
    @Required @Column string eventType;           /// e.g. logon.failed, user.privilege.assigned, rfc.call
    @Ref("log-sources") string logSourceId;
    @Column Severity severity = Severity.low;
    @Column EventStatus status = EventStatus.received;
    @Column string sourceIp;
    @Column string actorUser;
    string targetObject;
    @Column @DateTimeValue string occurredAt;
    @System @Ref("detection-rules") string matchedRuleId;
    @System @Ref("threat-indicators") string matchedIndicatorId;
    @System @Ref("alerts") string alertId;
    @JsonText string rawData;
    mixin AuditTrail;
}
