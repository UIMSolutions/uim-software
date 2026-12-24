/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.milestone;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Milestone of a project; billing and payment milestones carry an amount.
struct Milestone {
    enum entitySet = "milestones";
    enum collection = "ps_milestones";
    enum icon = "sap-icon://flag";
    enum editScope = Scope.Collaborate;                   /// reached milestones are reported by the project team
    enum createScope = Scope.Edit;
    enum deleteScope = Scope.Edit;
    /// What members of the project team change without the Edit scope.
    enum teamFields = ["isReached", "actualDate", "description"];

    mixin EntityKey;
    @Column string milestoneNumber;                       /// unique within the project; defaults to the key
    @Required @Column string name;
    @Required @Column @Ref("projects") ProjectId projectId;   /// fixed after creation
    @Ref("wbs-elements") WBSElementId wbsElementId;
    @Ref("network-activities") NetworkActivityId activityId;
    @LongText string description;
    @Column MilestoneCategory category = MilestoneCategory.project_;
    @Column @DateValue string plannedDate;
    @Range(0, 1e12) @Column double billingAmount = 0;
    @Code(3) string currency;                             /// defaults to the currency of the project
    @Column bool isReached;
    @DateValue string actualDate;                         /// defaults to today when reached
    @System bool overdue;                                 /// planned date passed and not reached (system)
    mixin AuditTrail;
}
