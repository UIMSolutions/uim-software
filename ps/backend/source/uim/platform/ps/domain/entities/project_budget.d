/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.project_budget;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Budget of a project or of one of its WBS elements, optionally for one fiscal year. Approval and release are
/// decisions; from then on only holders of the Approve scope change it.
struct ProjectBudget {
    enum entitySet = "budgets";
    enum collection = "ps_budgets";
    enum icon = "sap-icon://wallet";

    mixin EntityKey;
    @Required @Column @Ref("projects") ProjectId projectId;   /// fixed after creation
    @Column @Ref("wbs-elements") WBSElementId wbsElementId;   /// empty: budget of the whole project
    @LongText string description;
    @Column string fiscalYear;                            /// empty: all years
    @Range(0, 1e12) double originalBudget = 0;
    @Range(0, 1e12) double supplementBudget = 0;
    @Range(0, 1e12) double returnBudget = 0;
    @Range(-1e12, 1e12) double transferBudget = 0;        /// received (+) or given (-)
    @System @Column double currentBudget = 0;             /// original + supplement - return + transfer (system)
    @System @Column double assignedBudget = 0;            /// actual and committed costs in scope (system)
    @System @Column double availableBudget = 0;           /// (system)
    @Code(3) string currency;                             /// currency of the project
    @DateValue string validFrom;
    @DateValue string validTo;
    mixin ReleaseInfo;
    @Column BudgetStatus status = BudgetStatus.planned;
    mixin AuditTrail;
}
