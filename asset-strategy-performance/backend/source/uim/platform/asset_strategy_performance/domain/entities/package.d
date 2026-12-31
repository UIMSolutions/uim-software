/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.asset_strategy_performance.domain.entities.base;
    import uim.platform.asset_strategy_performance.domain.entities.location;
    import uim.platform.asset_strategy_performance.domain.entities.model;
    import uim.platform.asset_strategy_performance.domain.entities.equipment;
    import uim.platform.asset_strategy_performance.domain.entities.function_;
    import uim.platform.asset_strategy_performance.domain.entities.failure_mode;
    import uim.platform.asset_strategy_performance.domain.entities.assessment;
    import uim.platform.asset_strategy_performance.domain.entities.instruction;
    import uim.platform.asset_strategy_performance.domain.entities.indicator;
    import uim.platform.asset_strategy_performance.domain.entities.user;
    import uim.platform.asset_strategy_performance.domain.entities.role;
    import uim.platform.asset_strategy_performance.domain.entities.tenant;
    import uim.platform.asset_strategy_performance.domain.entities.notification;
    import uim.platform.asset_strategy_performance.domain.entities.stored_file;
}

/// All business entities, in launchpad order (asset register → strategy → condition).
alias BusinessEntities = AliasSeq!(Location, Model, Equipment, Function, FailureMode, Assessment, Instruction, Indicator);

/// Objects with a number that is unique per tenant.
alias NumberedObjects = AliasSeq!(Location, Model, Equipment, Instruction);

/// Objects that belong to a piece of equipment (or, alternatively, to a model).
alias EquipmentObjects = AliasSeq!(Function, FailureMode, Assessment, Instruction, Indicator);
