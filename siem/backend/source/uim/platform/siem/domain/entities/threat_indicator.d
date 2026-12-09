/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.threat_indicator;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Indicator of compromise from threat intelligence. Active indicators are matched against every ingested
/// event; a sighting raises an alert.
struct ThreatIndicator {
    enum entitySet = "threat-indicators";
    enum collection = "siem_threat_indicators";
    enum icon = "sap-icon://target-group";

    mixin EntityKey;
    @Required @Column string value;                       /// unique per type and tenant
    @Column IndicatorType indicatorType = IndicatorType.ip;
    @Column Severity severity = Severity.high;
    Confidence confidence = Confidence.medium;
    TlpLevel tlp = TlpLevel.amber;
    @Column string threatActor;
    string malwareFamily;
    string campaign;
    string source;                                        /// feed or report
    string tags;
    @DateTimeValue string validUntil;                     /// expires afterwards (housekeeping)
    @System long hitCount;                                /// sightings in events (system)
    @System @DateTimeValue string lastSeenAt;             /// last sighting (system)
    @LongText string description;
    @Column IndicatorStatus status = IndicatorStatus.active;
    mixin AuditTrail;
}
