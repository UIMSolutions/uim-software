/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.tracking_event;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Event reported by a carrier, a logistics provider or an IoT device about a tracked object. Events are
/// evidence: what happened, when and where cannot be changed afterwards. The status is set by the correlation.
struct TrackingEvent {
    enum entitySet = "tracking-events";
    enum collection = "gtt_tracking_events";
    enum icon = "sap-icon://activity-items";
    enum editScope = Scope.Report;                        /// posted by carriers and devices
    enum deleteScope = Scope.Edit;                        /// but only removed by tracking specialists

    mixin EntityKey;
    @Column string name;                                  /// defaults to the event type
    @LongText string description;
    @Column EventType eventType = EventType.statusChange;
    @Column TrackedObjectType trackedObjectType = TrackedObjectType.shipment;
    @Required string trackedObjectId;                     /// key or document number of the object
    @System @Column string objectNumber;                  /// document number of the matched object (system)
    @Column @DateTimeValue string eventTimestamp;         /// defaults to now
    @Column @Ref("locations") string locationId;
    string latitude;
    string longitude;
    string milestone;                                     /// milestone reached, or the new status (statusChange)
    string reportedBy;                                    /// defaults to the user
    @LongText string sensorData;
    @System @Column EventStatus status = EventStatus.created;
    @System string processingNote;                        /// why an event could not be matched (i18n key)
    mixin AuditTrail;
}
