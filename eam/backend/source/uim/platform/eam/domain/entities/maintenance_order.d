/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.maintenance_order;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Maintenance (work) order: plans, releases and documents the work on a technical object.
/// Released by a maintenance supervisor; technically completed by the technician, closed by the supervisor.
struct MaintenanceOrder {
    enum entitySet = "maintenance-orders";
    enum collection = "eam_maintenance_orders";
    enum icon = "sap-icon://wrench";

    mixin EntityKey;
    @Column string orderNumber;                           /// defaults to the key
    @Required @Column string name;                        /// short text
    @LongText string description;
    @Column OrderType orderType = OrderType.corrective;
    @Column Priority priority = Priority.medium;
    @Column @Ref("equipment") string equipmentId;
    @Ref("functional-locations") string functionalLocationId;   /// defaults to the equipment's location
    @Column @Ref("work-centers") string workCenterId;     /// defaults to the equipment's main work center
    @Ref("maintenance-notifications") string notificationId;
    @Ref("maintenance-plans") string maintenancePlanId;   /// set by the scheduling of a plan
    @Column @DateValue string plannedStartDate;
    @DateValue string plannedEndDate;                     /// defaults to the planned start
    @DateValue string actualStartDate;                    /// defaults to the day work starts
    @DateValue string actualEndDate;                      /// defaults to the day of technical completion
    @Range(0, 1e6) double plannedHours = 0;
    @Range(0, 1e6) double actualHours = 0;
    @Range(0, 1e12) double estimatedCost = 0;             /// defaults to planned hours × hourly rate
    @Range(0, 1e12) double actualCost = 0;                /// defaults to actual hours × hourly rate
    @Code(3) string currency = "EUR";
    string assignedTo;
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @System UserId completedBy;
    @System @DateTimeValue string completedAt;
    @LongText string notes;                               /// completion confirmation, findings
    @Column OrderStatus status = OrderStatus.created;
    mixin AuditTrail;
}
