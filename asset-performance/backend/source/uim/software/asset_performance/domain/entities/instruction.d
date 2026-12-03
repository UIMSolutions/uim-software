/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.instruction;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Maintenance / inspection work instruction.
struct Instruction {
    enum collection = "instructions";
    enum idPrefix = "ins";

    InstructionId id;
    TenantId tenantId;
    ModelId modelId;
    EquipmentId equipmentId;
    string name;
    string description;
    InstructionType instructionType = InstructionType.maintenance;
    InstructionPriority priority = InstructionPriority.medium;
    string version_;
    string steps;
    string safetyNotes;
    string requiredTools;
    string estimatedDuration;
    string publishedBy;
    string effectiveDate;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
