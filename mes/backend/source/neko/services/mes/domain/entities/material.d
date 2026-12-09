/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.material;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Material master (production view): finished and semi-finished products, components and packaging.
struct Material {
    enum entitySet = "materials";
    enum collection = "mes_materials";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Required @Column string materialNumber;
    @Required @Column string name;
    @Column MaterialType materialType = MaterialType.finished;
    @Column string materialGroup;
    @Required @Column string baseUnit = "EA";
    bool batchManaged = true;
    @Range(0, 36_500) long shelfLifeDays;
    @Range(0, 100) double scrapAllowancePercent = 0;   /// expected scrap, tolerated by the completion gate
    @LongText string description;
    @Column MaterialStatus status = MaterialStatus.active;
    mixin AuditTrail;
}
