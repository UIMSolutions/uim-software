/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.indicator;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Condition indicator (measured value with warning/critical thresholds).
/// `status` is derived from value and thresholds by the IndicatorEvaluator.
struct Indicator {
    enum collection = "indicators";
    enum idPrefix = "ind";

    IndicatorId id;
    TenantId tenantId;
    EquipmentId equipmentId;
    ModelId modelId;
    string name;
    string description;
    IndicatorType indicatorType = IndicatorType.temperature;
    IndicatorStatus status = IndicatorStatus.unknown;
    string value_;
    string unit;
    string thresholdWarning;
    string thresholdCritical;
    string measuredAt;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
