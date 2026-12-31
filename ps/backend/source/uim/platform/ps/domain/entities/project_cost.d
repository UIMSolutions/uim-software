/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.project_cost;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Cost record of a project: planned, committed and actual costs of a cost category, optionally assigned to a
/// WBS element or an activity. All cost totals are sums of these records.
struct ProjectCost {
    enum entitySet = "costs";
    enum collection = "ps_costs";
    enum icon = "sap-icon://money-bills";

    mixin EntityKey;
    @Column string documentNumber;                        /// defaults to the key
    @LongText string description;
    @Required @Column @Ref("projects") ProjectId projectId;   /// fixed after creation
    @Ref("wbs-elements") WBSElementId wbsElementId;       /// defaults to the element of the activity
    @Ref("network-activities") NetworkActivityId activityId;
    @Column CostCategory costCategory = CostCategory.labor;
    string costElement;
    @Column @DateValue string postingDate;                /// defaults to today
    @Range(0, 1e12) @Column double plannedCost = 0;
    @Range(-1e12, 1e12) @Column double actualCost = 0;    /// negative for credits
    @Range(0, 1e12) @Column double committedCost = 0;
    @System double remainingCost = 0;                     /// planned - actual - committed, at least 0 (system)
    @Code(3) string currency;                             /// currency of the project
    string fiscalYear;                                    /// defaults to the year of the posting date
    string period;                                        /// defaults to the month of the posting date
    mixin AuditTrail;
}
