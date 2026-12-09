/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.eam.domain.entities.base;
    import uim.platform.eam.domain.entities.functional_location;
    import uim.platform.eam.domain.entities.work_center;
    import uim.platform.eam.domain.entities.equipment;
    import uim.platform.eam.domain.entities.material_bom;
    import uim.platform.eam.domain.entities.maintenance_notification;
    import uim.platform.eam.domain.entities.maintenance_order;
    import uim.platform.eam.domain.entities.maintenance_plan;
    import uim.platform.eam.domain.entities.maintenance_item;
    import uim.platform.eam.domain.entities.user;
    import uim.platform.eam.domain.entities.tenant;
}

/// All business entities, in launchpad order (technical objects → execution → preventive maintenance).
alias BusinessEntities = AliasSeq!(FunctionalLocation, Equipment, WorkCenter, MaterialBOM,
    MaintenanceNotification, MaintenanceOrder, MaintenancePlan, MaintenanceItem);
