/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.work_center;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Work center: a production line, machine group or test bench that executes operations.
/// Its ideal rate and shift calendar are the basis of the OEE figures; maintenance or a block stops it.
struct WorkCenter {
    enum entitySet = "work-centers";
    enum collection = "mes_work_centers";
    enum icon = "sap-icon://factory";

    mixin EntityKey;
    @Required @Column string workCenterCode;
    @Required @Column string name;
    @Column string plant;
    @Column WorkCenterCategory category = WorkCenterCategory.assembly;
    string costCenter;
    @Range(0, 24) double hoursPerShift = 8;
    @Range(0, 4) long shiftsPerDay = 1;
    @Range(0, 1e9) double idealRatePerHour = 0;   /// units per hour at full speed (OEE performance)
    string responsible;
    @LongText string description;
    @Column WorkCenterStatus status = WorkCenterStatus.active;
    mixin AuditTrail;
}
