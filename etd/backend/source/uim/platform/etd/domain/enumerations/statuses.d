/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.enumerations.statuses;

@safe:

enum SystemType {
    s4hana,
    abap,
    btp,
    hana,
    identity,
    database,
    network,
    cloud,
    other
}

enum LogSourceStatus {
    onboarding,
    active,
    silent,      /// no events within the expected interval
    error,
    retired
}

enum EventStatus {
    received,
    correlated,  /// matched a rule or indicator and raised an alert
    ignored,
    archived
}

/// Detection rule lifecycle; "active" requires the Approve scope.
enum RuleStatus {
    draft,
    testing,
    active,
    disabled,
    retired
}

enum AlertStatus {
    open,
    investigating,
    escalated,      /// turned into an incident
    falsePositive,
    closed
}

/// Incident lifecycle (NIST SP 800-61).
enum IncidentStatus {
    open,
    triaged,
    investigating,
    contained,
    eradicated,
    recovered,
    closed,
    falsePositive
}

enum IncidentCategory {
    bruteForce,
    credentialCompromise,
    privilegeEscalation,
    dataExfiltration,
    malware,
    insiderThreat,
    policyViolation,
    other
}

enum IndicatorType {
    ip,
    domain,
    url,
    fileHash,
    email,
    user
}

enum IndicatorStatus {
    active,
    expired,
    revoked,
    allowListed
}

/// Severity, ordered from least to most severe.
enum Severity {
    low,
    medium,
    high,
    critical
}
