/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.model;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Equipment model: the manufacturer's template of a type of equipment (nominal reliability, design life, the
/// indicators it supports). Equipment refers to a published model and inherits its manufacturer.
struct Model {
    enum entitySet = "models";
    enum collection = "asp_models";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Column string modelNumber;                           /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column string manufacturer;
    @Column ModelCategory category = ModelCategory.mechanical;
    string modelVersion = "1";
    string isoStandard;                                   /// e.g. ISO 14224 equipment class
    @LongText string supportedIndicators;                 /// comma-separated indicator types, e.g. "vibration, temperature"
    @Range(0, 200) long designLifeYears;
    @Range(0, 10_000_000) double mtbfHours = 0;           /// nominal mean time between failures
    @System @Column long equipmentCount;                  /// equipment of this model (system)
    @System UserId publishedBy;
    @System @DateTimeValue string publishedAt;
    @Column ModelStatus status = ModelStatus.draft;
    mixin AuditTrail;
}
