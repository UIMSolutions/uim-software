/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.enumerations.statuses;

@safe:

/// One severity scale for events, alerts, incidents, rules and indicators (ordered: compare with < / >).
enum Severity {
    informational,
    low,
    medium,
    high,
    critical
}

// --- Assets ---------------------------------------------------------------------------------------------------

enum AssetType {
    server,
    workstation,
    networkDevice,
    cloudInstance,
    container,
    iot,
    mobile,
    application
}

/// Business criticality of an asset (raises the risk of alerts on it).
enum AssetCriticality {
    low,
    medium,
    high,
    critical
}

/// Monitored asset: active → maintenance ↔ active → decommissioned (final, Approve).
enum AssetStatus {
    active,
    maintenance,
    decommissioned
}

// --- Threat intelligence --------------------------------------------------------------------------------------

/// Indicator of compromise (IOC) type: what part of an event is compared with the value.
enum IndicatorType {
    ip,
    domain,
    url,
    fileHash,
    email,
    fileName,
    userAgent
}

enum Confidence {
    low,
    medium,
    high
}

/// Traffic Light Protocol 2.0: how far the indicator may be shared.
enum TlpLevel {
    clear,
    green,
    amber,
    red
}

/// active (matched against events) → expired (validity passed) ↔ active; revoked (final, Approve).
enum IndicatorStatus {
    active,
    expired,
    revoked
}

// --- Detection ------------------------------------------------------------------------------------------------

enum RuleType {
    singleEvent,       /// every matching event raises (or extends) an alert
    threshold,         /// N matching events of one group within the time window
    threatIntel        /// events matching an active threat indicator (the rule only sets severity / MITRE)
}

/// Comparison of the rule's field condition.
enum MatchOperator {
    equals,
    notEquals,
    contains,
    startsWith,
    endsWith
}

/// Event attribute that groups threshold counting and alert de-duplication.
enum GroupBy {
    none,
    sourceIp,
    destinationIp,
    username,
    hostname,
    assetId
}

/// draft → testing → enabled (Approve) ↔ disabled → retired (final). Testing rules count hits but raise no alerts.
enum RuleStatus {
    draft,
    testing,
    enabled,
    disabled,
    retired
}

// --- Events ---------------------------------------------------------------------------------------------------

enum EventSource {
    syslog,
    cef,
    leef,
    json,
    windows,
    linux,
    cloud,
    firewall,
    endpoint,
    application
}

enum EventOutcome {
    unknown,
    success,
    failure
}

/// received → processed (no detection) / correlated (part of an alert); suppressed and archived by analysts.
/// Events are evidence: apart from the status and the suppression reason they never change.
enum EventStatus {
    received,
    processed,
    correlated,
    suppressed,
    archived
}

// --- Alerts and incidents -------------------------------------------------------------------------------------

/// open → acknowledged → investigating → resolved | falsePositive; escalated into an incident (resolved when the
/// incident closes). Resolved alerts can be reopened; false positives are final.
enum AlertStatus {
    open,
    acknowledged,
    investigating,
    escalated,
    resolved,
    falsePositive
}

/// NIST SP 800-61 phases: open → investigating → contained → eradicated → recovered → closed (Approve, final).
enum IncidentStatus {
    open,
    investigating,
    contained,
    eradicated,
    recovered,
    closed
}

enum IncidentCategory {
    malware,
    phishing,
    unauthorizedAccess,
    dataExfiltration,
    denialOfService,
    insiderThreat,
    policyViolation,
    vulnerabilityExploit,
    other
}
