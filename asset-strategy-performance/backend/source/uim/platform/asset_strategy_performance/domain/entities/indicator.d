/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.indicator;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Condition indicator of a piece of equipment (temperature, vibration, ...): the last reading against the warning
/// and critical thresholds gives the status (system). Readings are recorded by technicians (Collaborate).
struct Indicator {
    enum entitySet = "indicators";
    enum collection = "asp_indicators";
    enum icon = "sap-icon://line-chart";
    enum editScope = Scope.Collaborate;                   /// readings are field work
    enum deleteScope = Scope.Edit;

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("equipment") string equipmentId;
    @Column IndicatorType indicatorType = IndicatorType.temperature;
    @Required string unit;
    @Column double currentValue = 0;
    @Column @DateTimeValue string measuredAt;             /// empty: no reading yet
    double thresholdWarning = 0;
    double thresholdCritical = 0;
    ThresholdDirection direction = ThresholdDirection.above;
    @System double previousValue = 0;                     /// reading before the last one (system)
    @System long breaches;                                /// how often the indicator entered warning or critical (system)
    @System @Column IndicatorStatus status;               /// (system)
    mixin AuditTrail;
}
