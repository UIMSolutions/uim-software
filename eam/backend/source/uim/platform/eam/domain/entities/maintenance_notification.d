/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.maintenance_notification;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Maintenance notification: reports a malfunction, a breakdown or a maintenance request for a technical object.
/// A planner turns it into a maintenance order; the required dates follow from the priority.
struct MaintenanceNotification {
    enum entitySet = "maintenance-notifications";
    enum collection = "eam_maintenance_notifications";
    enum icon = "sap-icon://message-warning";

    mixin EntityKey;
    @Column string notificationNumber;                    /// defaults to the key
    @Required @Column string name;                        /// short text
    @LongText string description;
    @Column NotificationType notificationType = NotificationType.malfunction;
    @Column Priority priority = Priority.medium;
    @Column @Ref("equipment") string equipmentId;
    @Ref("functional-locations") string functionalLocationId;   /// defaults to the equipment's location
    @Column bool breakdown;                               /// the object is down
    @DateTimeValue string malfunctionStart;
    @DateTimeValue string malfunctionEnd;
    string reportedBy;                                    /// defaults to the reporting user
    @DateValue string requiredStartDate;                  /// defaults from the priority
    @DateValue string requiredEndDate;                    /// defaults from the priority
    @System @Ref("maintenance-orders") string orderId;    /// order created from the notification (system)
    @Column NotificationStatus status = NotificationStatus.outstanding;
    mixin AuditTrail;
}
