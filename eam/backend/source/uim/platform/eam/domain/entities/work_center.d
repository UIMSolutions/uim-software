/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.work_center;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Maintenance work center: workshop, crew or external service provider that performs the work.
/// Its capacity limits the backlog, its hourly rate prices the planned and actual work of orders.
struct WorkCenter {
    enum entitySet = "work-centers";
    enum collection = "eam_work_centers";
    enum icon = "sap-icon://group";

    mixin EntityKey;
    @Required @Column string workCenterCode;              /// e.g. "MECH-01"
    @Required @Column string name;
    @LongText string description;
    @Column WorkCenterCategory category = WorkCenterCategory.workshop;
    string plantSection;
    string costCenter;
    @Column @Range(0, 1e6) double capacityHoursPerDay = 8;
    @Range(0, 1e6) double hourlyRate = 0;
    @Code(3) string currency = "EUR";
    @Column string responsiblePerson;
    @Column WorkCenterStatus status = WorkCenterStatus.active;
    mixin AuditTrail;
}
