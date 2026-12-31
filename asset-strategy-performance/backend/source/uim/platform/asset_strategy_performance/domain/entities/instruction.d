/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.instruction;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Maintenance instruction (task list) for a piece of equipment or a model, optionally mitigating a failure mode.
/// Released by the asset manager (Approve); released instructions are locked and revised with a new revision.
/// Steps are given one per line (or separated by ';').
struct Instruction {
    enum entitySet = "instructions";
    enum collection = "asp_instructions";
    enum icon = "sap-icon://wrench";

    mixin EntityKey;
    @Column string instructionNumber;                     /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column @Ref("equipment") string equipmentId;         /// equipment or model is required
    @Ref("models") string modelId;
    @Ref("failure-modes") string failureModeId;           /// failure mode mitigated by the instruction
    @Column InstructionType instructionType = InstructionType.maintenance;
    @Column Priority priority = Priority.medium;
    @LongText string steps;
    @System long stepCount;                               /// (system)
    @LongText string safetyNotes;
    string requiredTools;
    @Range(0, 10_000) double estimatedHours = 0;
    @Range(0, 36_500) long intervalDays;                  /// recurring task interval (time-based maintenance)
    @DateValue string effectiveDate;
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
