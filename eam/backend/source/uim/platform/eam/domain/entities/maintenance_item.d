/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.maintenance_item;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Maintenance item of a plan: which technical object is maintained, by which work center and with which task
/// list. Scheduling the plan creates an order of the item's order type for every active item.
struct MaintenanceItem {
    enum entitySet = "maintenance-items";
    enum collection = "eam_maintenance_items";
    enum icon = "sap-icon://task";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("maintenance-plans") string maintenancePlanId;
    @Column @Ref("equipment") string equipmentId;
    @Ref("functional-locations") string functionalLocationId;   /// defaults to the equipment's location
    @Column @Ref("work-centers") string workCenterId;     /// defaults to the equipment's main work center
    @Column OrderType orderType = OrderType.preventive;
    Priority priority = Priority.medium;
    @Range(0, 1e6) double plannedHours = 0;
    @LongText string taskList;                            /// operations of the task list
    @Column ItemStatus status = ItemStatus.active;
    mixin AuditTrail;
}
