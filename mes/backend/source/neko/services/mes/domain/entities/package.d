/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities;

import std.meta : AliasSeq;

public {
    import neko.services.mes.domain.entities.base;
    import neko.services.mes.domain.entities.work_center;
    import neko.services.mes.domain.entities.material;
    import neko.services.mes.domain.entities.production_order;
    import neko.services.mes.domain.entities.operation;
    import neko.services.mes.domain.entities.production_confirmation;
    import neko.services.mes.domain.entities.material_consumption;
    import neko.services.mes.domain.entities.batch;
    import neko.services.mes.domain.entities.quality_inspection;
    import neko.services.mes.domain.entities.nonconformance;
    import neko.services.mes.domain.entities.downtime_event;
    import neko.services.mes.domain.entities.user;
}

/// All business entities, in launchpad order (master data → execution → quality and traceability).
alias BusinessEntities = AliasSeq!(WorkCenter, Material, ProductionOrder, Operation, ProductionConfirmation,
    DowntimeEvent, QualityInspection, Nonconformance, Batch, MaterialConsumption);
