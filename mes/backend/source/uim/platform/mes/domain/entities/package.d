/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.mes.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.mes.domain.entities.base;
    import uim.platform.mes.domain.entities.work_center;
    import uim.platform.mes.domain.entities.material;
    import uim.platform.mes.domain.entities.production_order;
    import uim.platform.mes.domain.entities.operation;
    import uim.platform.mes.domain.entities.production_confirmation;
    import uim.platform.mes.domain.entities.material_consumption;
    import uim.platform.mes.domain.entities.batch;
    import uim.platform.mes.domain.entities.quality_inspection;
    import uim.platform.mes.domain.entities.nonconformance;
    import uim.platform.mes.domain.entities.downtime_event;
    import uim.platform.mes.domain.entities.user;
}

/// All business entities, in launchpad order (master data → execution → quality and traceability).
alias BusinessEntities = AliasSeq!(WorkCenter, Material, ProductionOrder, Operation, ProductionConfirmation,
    DowntimeEvent, QualityInspection, Nonconformance, Batch, MaterialConsumption);
