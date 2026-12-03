/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.threat_indicator;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Indicator of compromise (IOC). Active indicators are matched against the source IP, the acting user
/// and the target object of incoming security events.
struct ThreatIndicator {
    enum entitySet = "threat-indicators";
    enum collection = "etd_threat_indicators";
    enum icon = "sap-icon://warning2";

    mixin EntityKey;
    @Column IndicatorType indicatorType = IndicatorType.ip;
    @Required @Column string value;
    @Column Severity severity = Severity.medium;
    @Column IndicatorStatus status = IndicatorStatus.active;
    @Range(0, 100) @Column long confidence = 50;
    @Column string source;
    @DateValue string validUntil;
    @System @DateTimeValue string lastSeenAt;
    @System long hitCount;
    @System string externalRef;                  /// reference of the last threat intelligence sync
    @LongText string description;
    mixin AuditTrail;
}
