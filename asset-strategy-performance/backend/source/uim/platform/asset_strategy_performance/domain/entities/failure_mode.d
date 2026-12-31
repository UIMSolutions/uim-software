/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.failure_mode;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Failure mode (FMEA line) of a piece of equipment or of a model: cause, effect, detection and mitigation, rated by
/// severity, occurrence and detection (1..10). The risk priority number S × O × D and the risk level are derived.
/// Reported by technicians (Collaborate); risk acceptance is a decision (Approve).
struct FailureMode {
    enum entitySet = "failure-modes";
    enum collection = "asp_failure_modes";
    enum icon = "sap-icon://quality-issue";
    enum editScope = Scope.Collaborate;                   /// reported and analysed by everyone in the field
    enum deleteScope = Scope.Edit;                        /// but only removed by reliability engineers

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Column @Ref("equipment") string equipmentId;         /// equipment or model is required
    @Ref("models") string modelId;
    @Ref("functions") string functionId;                  /// the function that fails (of the same equipment)
    @Column FailureCategory category = FailureCategory.mechanical;
    @LongText string cause;
    @LongText string effect;
    @LongText string detectionMethod;
    @LongText string mitigation;                          /// required once a mitigation is planned
    @Range(1, 10) long severity = 5;
    @Range(1, 10) long occurrence = 5;
    @Range(1, 10) long detection = 5;                     /// 10 = cannot be detected
    @System @Column long riskPriorityNumber;              /// severity × occurrence × detection (system)
    @System @Column RiskLevel riskLevel;                  /// from the risk priority number and the severity (system)
    @Column string assignedTo;                            /// username
    mixin DueDate;                                        /// mitigation due
    @System UserId decidedBy;                             /// who accepted the risk
    @System @DateTimeValue string decidedAt;
    @Column FailureModeStatus status = FailureModeStatus.identified;
    mixin AuditTrail;
}
