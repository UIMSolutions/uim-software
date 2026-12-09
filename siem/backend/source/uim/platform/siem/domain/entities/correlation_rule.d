/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.correlation_rule;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Detection rule of the correlation engine. An event matches when it reaches the minimum severity, has the
/// category / event type (if set) and fulfils the field condition (if set). Threshold rules raise an alert when
/// `threshold` matching events of one group arrive within `windowSeconds`.
struct CorrelationRule {
    enum entitySet = "correlation-rules";
    enum collection = "siem_correlation_rules";
    enum icon = "sap-icon://chain-link";
    enum editScope = Scope.Engineer;                        /// maintained by detection engineers

    mixin EntityKey;
    @Required @Column string ruleCode;                    /// unique per tenant, e.g. DET-0001
    @Required @Column string name;
    @Column RuleType ruleType = RuleType.singleEvent;
    @Column Severity severity = Severity.medium;          /// severity of raised alerts
    Severity minSeverity = Severity.informational;        /// events below are ignored
    string matchCategory;                                 /// event category, empty: any
    string matchEventType;                                /// event type, empty: any
    string matchField;                                    /// event field of the condition, e.g. outcome, action
    MatchOperator matchOperator = MatchOperator.equals;
    string matchValue;
    GroupBy groupBy = GroupBy.sourceIp;
    @Range(1, 100_000) long threshold = 1;
    @Range(0, 604_800) long windowSeconds = 300;
    string mitreTactic;                                   /// e.g. TA0006 Credential Access
    string mitreTechnique;                                /// e.g. T1110 Brute Force
    @System long hitCount;                                /// matching events (system)
    @System long alertCount;                              /// alerts raised (system)
    @System @DateTimeValue string lastTriggeredAt;        /// (system)
    @System UserId approvedBy;                            /// who enabled the rule (system)
    @System @DateTimeValue string approvedAt;
    @LongText string description;
    @Column RuleStatus status = RuleStatus.draft;
    mixin AuditTrail;
}
