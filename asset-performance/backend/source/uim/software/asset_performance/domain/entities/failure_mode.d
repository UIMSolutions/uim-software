/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.failure_mode;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// FMEA failure mode. `riskPriorityNumber` = severity x occurrence x detectability (1..1000).
struct FailureMode {
    enum collection = "failure-modes";
    enum idPrefix = "fm";

    FailureModeId id;
    TenantId tenantId;
    ModelId modelId;
    EquipmentId equipmentId;
    string name;
    string description;
    FailureSeverity severity = FailureSeverity.minor;
    FailureCategory category = FailureCategory.mechanical;
    string cause;
    string effect;
    string detection;
    string mitigation;
    int occurrenceProbability;
    int detectability;
    int riskPriorityNumber;
    RiskClass riskClass = RiskClass.low;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
