/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.security_event;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Normalized security event (log record) of a source system. Events are evidence: once received only the
/// status (suppress, archive) and the suppression reason change.
struct SecurityEvent {
    enum entitySet = "security-events";
    enum collection = "siem_security_events";
    enum icon = "sap-icon://activity-items";

    mixin EntityKey;
    @Required @Column @DateTimeValue string timestamp;   /// when it happened at the source
    @Required @Column string message;
    @Column EventSource source = EventSource.syslog;
    @Column Severity severity = Severity.informational;
    @Column string category;                             /// e.g. authentication, network, malware, process
    string eventType;                                    /// e.g. login, connection, dns-query, file-write
    string action;                                       /// e.g. allow, deny, create, delete
    EventOutcome outcome = EventOutcome.unknown;
    @Column string sourceIp;
    @Range(0, 65_535) long sourcePort;
    string destinationIp;
    @Range(0, 65_535) long destinationPort;
    string protocol;
    @Column string username;
    string hostname;
    string url;
    string fileHash;
    string fileName;
    string email;
    string userAgent;
    @Ref("assets") string assetId;                       /// derived from IP address / host name
    @LongText string rawLog;
    @System @DateTimeValue string receivedAt;            /// (system)
    @System @Ref("alerts") string alertId;               /// alert the event is part of (system)
    @System string matchedRules;                         /// rule codes that matched (system)
    @System string matchedIndicators;                    /// indicator values that matched (system)
    string suppressionReason;
    @Column EventStatus status = EventStatus.received;
    mixin AuditTrail;
}
