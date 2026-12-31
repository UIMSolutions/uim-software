/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.tracking_model;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Tracking model: which events are expected for an object type and which milestones measure the progress of a
/// process. The activation is a decision (Approve).
struct TrackingModel {
    enum entitySet = "tracking-models";
    enum collection = "gtt_tracking_models";
    enum icon = "sap-icon://org-chart";
    enum editScope = Scope.Model;                         /// maintained by model designers

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Column TrackedObjectType trackedObjectType = TrackedObjectType.shipment;
    @LongText string expectedEvents;                      /// comma-separated event types, in order
    @LongText string milestones;                          /// comma-separated milestone names, in order
    @LongText string correlationRules;                    /// documentation
    @LongText string exceptionRules;                      /// documentation
    @Column string version_ = "1.0";                      /// "version" in JSON
    @System UserId activatedBy;
    @System @Column @DateTimeValue string activatedAt;
    @Column ModelStatus status = ModelStatus.draft;
    mixin AuditTrail;
}
