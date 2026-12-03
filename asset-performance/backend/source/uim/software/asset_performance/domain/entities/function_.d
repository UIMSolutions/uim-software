/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.function_;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// RCM function (what the asset must do, in which operating context).
struct Function {
    enum collection = "functions";
    enum idPrefix = "fn";

    FunctionId id;
    TenantId tenantId;
    EquipmentId equipmentId;
    ModelId modelId;
    LocationId locationId;
    string name;
    string description;
    FunctionStatus status = FunctionStatus.operational;
    string operatingContext;
    string performanceStandard;
    string failureDefinition;
    string redundancy;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
