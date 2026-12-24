/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.entities.project;

import uim.platform.ps.domain.entities.base;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.types;

@safe:

/// Project definition: the root of the work breakdown structure. Totals, progress and budget consumption are
/// rolled up by the system from costs, activities and budgets.
struct Project {
    enum entitySet = "projects";
    enum collection = "ps_projects";
    enum icon = "sap-icon://project-definition-triangle-2";

    mixin EntityKey;
    @Required @Column string projectDefinition;           /// project number, unique per tenant
    @Required @Column string name;
    @LongText string description;
    @Column ProjectType projectType = ProjectType.overheadCostProject;
    string companyCode;
    string controllingArea;
    string profitCenter;
    string responsiblePerson;
    string projectManager;                                /// user name: receives the notifications of the project
    @DateValue string plannedStartDate;
    @Column @DateValue string plannedFinishDate;
    @DateValue string actualStartDate;                    /// defaults to the release date
    @DateValue string actualFinishDate;                   /// defaults to the date of technical completion
    BillingType billingType = BillingType.timeAndMaterial;
    @Code(3) string currency = "EUR";
    string projectProfile;
    string network;
    bool budgetControlActive;                             /// postings beyond the released budget are rejected
    @System @Column double progress = 0;                  /// percent, weighted by the planned work (system)
    @System double totalPlannedCost = 0;                  /// (system)
    @System double totalActualCost = 0;                   /// (system)
    @System double totalCommittedCost = 0;                /// (system)
    @System double totalBudget = 0;                       /// released budgets (system)
    @System double budgetUsage = 0;                       /// percent: (actual + committed) / budget (system)
    @System @Column BudgetHealth budgetHealth;            /// (system)
    @System bool overdue;                                 /// planned finish passed and not completed (system)
    mixin ReleaseInfo;
    @Column ProjectStatus status = ProjectStatus.created;
    mixin AuditTrail;
}
