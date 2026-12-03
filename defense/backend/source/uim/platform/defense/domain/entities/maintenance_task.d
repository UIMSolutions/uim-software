/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.maintenance_task;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Maintenance follow-up for equipment of a contingent.
struct MaintenanceTask {
    enum entitySet = "maintenance-tasks";
    enum collection = "defense_maintenance_tasks";
    enum icon = "sap-icon://wrench";

    mixin EntityKey;
    @Required @Column @Ref("contingents") string contingentId;
    @Required @Column string equipmentId;
    @Required @Column string taskType;
    @Column Priority priority = Priority.medium;
    @Column @DateValue string dueAt;
    @Column MaintenanceTaskStatus status = MaintenanceTaskStatus.planned;
    string locationId;
    mixin AuditTrail;
}
