/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.enumerations.statuses;

import std.ascii : isAlphaNum, toLower;

@safe:

enum ProjectType {
    customerProject,
    overheadCostProject,
    capitalInvestmentProject,
    maintenanceProject
}

/// Lifecycle of a project: created -> released (Approve) -> technically_completed -> closed (Approve).
/// Locking (Approve) freezes a project with all its objects until it is unlocked.
enum ProjectStatus {
    created,
    released,
    technically_completed,
    closed,
    locked
}

enum WBSElementType {
    accountAssignment,
    planningElement,
    billingElement,
    summaryElement
}

/// Lifecycle of a WBS element: created -> released -> technically_completed -> closed.
enum WBSElementStatus {
    created,
    released,
    technically_completed,
    closed
}

enum ActivityType {
    internalProcessing,
    externalProcessing,
    generalCosts,
    serviceActivity
}

/// Lifecycle of an activity: created -> released -> confirmed -> technically_completed -> closed.
enum ActivityStatus {
    created,
    released,
    confirmed,
    technically_completed,
    closed
}

enum MilestoneCategory {
    project_,
    billingMilestone,
    paymentMilestone
}

enum CostCategory {
    labor,
    material,
    external,
    overhead,
    travel,
    other
}

/// Lifecycle of a budget: planned -> approved -> released <-> locked (all decisions, Approve).
enum BudgetStatus {
    planned,
    approved,
    released,
    locked
}

/// Consumption of the released budget of a project (system): warning from 90 %, exceeded above 100 %.
enum BudgetHealth {
    none,
    ok,
    warning,
    exceeded
}

enum BillingType {
    fixedPrice,
    timeAndMaterial,
    milestone,
    progressBilling
}

/// Spelling-independent form of a name: "In Review", "in-review" and "inReview" are the same.
string normalized(string s) pure nothrow {
    string result;
    foreach (char c; s)
        if (c.isAlphaNum) result ~= c.toLower;
    return result;
}

/// Looks up an enum member independent of case and separators.
bool tryEnum(E)(string text, out E value) pure if (is(E == enum)) {
    import std.traits : EnumMembers;

    immutable wanted = normalized(text);
    if (!wanted.length) return false;
    static foreach (i, m; EnumMembers!E)
        if (normalized(__traits(identifier, EnumMembers!E[i])) == wanted) {
            value = m;
            return true;
        }
    return false;
}

unittest {
    ProjectStatus s;
    assert(tryEnum("Technically Completed", s) && s == ProjectStatus.technically_completed);
    assert(tryEnum("RELEASED", s) && s == ProjectStatus.released);
    assert(!tryEnum("nowhere", s) && !tryEnum("", s));
    MilestoneCategory c;
    assert(tryEnum("project", c) && c == MilestoneCategory.project_);
}
