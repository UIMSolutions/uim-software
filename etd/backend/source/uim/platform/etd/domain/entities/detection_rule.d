/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.detection_rule;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Attack detection pattern: raises an alert when at least `threshold` events of the matching type
/// occur within `windowMinutes` (per log source). `eventType` may end with "*" (prefix match).
/// Activating a rule is a SecurityLead decision (Approve scope).
struct DetectionRule {
    enum entitySet = "detection-rules";
    enum collection = "etd_detection_rules";
    enum icon = "sap-icon://filter";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column string eventType;
    @Column Severity severity = Severity.medium;
    @Column RuleStatus status = RuleStatus.draft;
    @Range(1, 100_000) long threshold = 1;
    @Range(1, 10_080) long windowMinutes = 15;
    @Column string mitreTactic;                  /// MITRE ATT&CK tactic, e.g. TA0006 Credential Access
    string mitreTechnique;                       /// MITRE ATT&CK technique, e.g. T1110 Brute Force
    @LongText string queryPattern;
    @LongText string description;
    @System long triggerCount;
    @System @DateTimeValue string lastTriggeredAt;
    mixin AuditTrail;
}
