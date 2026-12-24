/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.wbs_element;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Work breakdown structure element: a deliverable of a project, hierarchical through `parentId`.
/// Costs and progress include the elements below it.
struct WBSElement {
    enum entitySet = "wbs-elements";
    enum collection = "ps_wbs_elements";
    enum icon = "sap-icon://org-chart";

    mixin EntityKey;
    @Required @Column string wbsCode;                     /// unique within the project, e.g. P-100.1.2
    @Column string name;
    @Required @Column @Ref("projects") ProjectId projectId;   /// fixed after creation
    @Ref("wbs-elements") WBSElementId parentId;           /// superior element of the same project
    @LongText string description;
    @Column WBSElementType elementType = WBSElementType.planningElement;
    bool isAccountAssignment;
    bool isPlanningElement = true;
    bool isBillingElement;
    string responsiblePerson;
    string workCenter;
    string profitCenter;
    string costCenter;
    @DateValue string plannedStartDate;
    @Column @DateValue string plannedFinishDate;
    @DateValue string actualStartDate;
    @DateValue string actualFinishDate;
    @System int level;                                    /// depth in the hierarchy, 1 = top (system)
    @System @Column double progress = 0;                  /// percent, including the elements below (system)
    @System double plannedCost = 0;                       /// including the elements below (system)
    @System double actualCost = 0;                        /// including the elements below (system)
    @System string currency;                              /// currency of the project (system)
    @System bool overdue;                                 /// (system)
    @Column WBSElementStatus status = WBSElementStatus.created;
    mixin AuditTrail;
}
