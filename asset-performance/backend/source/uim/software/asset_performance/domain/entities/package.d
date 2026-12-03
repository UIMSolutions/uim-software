/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities;

public {
    import uim.software.asset_performance.domain.entities.equipment;
    import uim.software.asset_performance.domain.entities.model;
    import uim.software.asset_performance.domain.entities.location;
    import uim.software.asset_performance.domain.entities.failure_mode;
    import uim.software.asset_performance.domain.entities.assessment;
    import uim.software.asset_performance.domain.entities.instruction;
    import uim.software.asset_performance.domain.entities.function_;
    import uim.software.asset_performance.domain.entities.indicator;
    import uim.software.asset_performance.domain.entities.user;
}

import std.meta : AliasSeq;

/// All business entities managed through the generic CRUD pipeline.
alias BusinessEntities = AliasSeq!(Equipment, Model, Location, FailureMode, Assessment, Instruction, Function, Indicator);
