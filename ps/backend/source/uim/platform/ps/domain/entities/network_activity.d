/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.network_activity;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Network activity (work package) of a project. Team members confirm their work here.
struct NetworkActivity {
    enum entitySet = "network-activities";
    enum collection = "ps_network_activities";
    enum icon = "sap-icon://activity-2";
    enum editScope = Scope.Collaborate;                   /// work is confirmed by the project team
    enum createScope = Scope.Edit;
    enum deleteScope = Scope.Edit;
    /// What members of the project team change without the Edit scope.
    enum teamFields = ["status", "actualWork", "actualStartDate", "actualFinishDate", "description"];

    mixin EntityKey;
    @Required @Column string activityNumber;              /// unique within the project
    @Column string name;
    @Required @Column @Ref("projects") ProjectId projectId;   /// fixed after creation
    @Ref("wbs-elements") WBSElementId wbsElementId;
    string predecessors;                                  /// comma-separated keys of activities of the same project
    @LongText string description;
    @Column ActivityType activityType = ActivityType.internalProcessing;
    string workCenter;
    string controlKey;
    @Range(0, 1_000_000) double plannedWork = 0;          /// hours
    @Range(0, 1_000_000) double actualWork = 0;           /// hours, from release on
    @System double remainingWork = 0;                     /// (system)
    @DateValue string plannedStartDate;
    @Column @DateValue string plannedFinishDate;
    @DateValue string actualStartDate;
    @DateValue string actualFinishDate;
    @System @Column double progress = 0;                  /// percent (system)
    @System double plannedCost = 0;                       /// from the cost records of the activity (system)
    @System double actualCost = 0;                        /// from the cost records of the activity (system)
    @System string currency;                              /// currency of the project (system)
    @System bool overdue;                                 /// (system)
    @Column ActivityStatus status = ActivityStatus.created;
    mixin AuditTrail;
}
