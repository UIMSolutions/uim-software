/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.function_;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Function of a piece of equipment in its operating context (RCM step 1): what it must do, to which performance
/// standard, and what counts as a functional failure.
struct Function {
    enum entitySet = "functions";
    enum collection = "asp_functions";
    enum icon = "sap-icon://process";

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("equipment") string equipmentId;
    @Column FunctionType functionType = FunctionType.primary;
    @LongText string operatingContext;
    string performanceStandard;                           /// e.g. "deliver 120 m³/h at 6 bar"
    @LongText string failureDefinition;                   /// functional failure
    bool redundant;                                       /// a standby unit takes over
    @Column FunctionStatus status = FunctionStatus.operational;
    mixin AuditTrail;
}
