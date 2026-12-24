/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.services.ps_engine;

import std.algorithm.comparison : max, min;
import std.algorithm.searching : canFind;
import std.math : isNaN, round;
import std.string : strip;
import uim.platform.ps.domain.entities;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.services.validator : isoToUnix;
import uim.platform.ps.domain.types;

@safe:

/// Project system rules that need no repositories (pure functions): progress, schedule, budgets and their
/// consumption.
struct PsEngine {
    /// Budget consumption (percent) from which a project is flagged.
    enum double budgetWarningPercent = 90;

    // --- Schedule -----------------------------------------------------------------------------------------------

    static bool isOpen(ProjectStatus s) pure nothrow {
        return s == ProjectStatus.created || s == ProjectStatus.released;
    }

    static bool isOpen(WBSElementStatus s) pure nothrow {
        return s == WBSElementStatus.created || s == WBSElementStatus.released;
    }

    /// Activities that still need work; confirmed ones are done.
    static bool isOpen(ActivityStatus s) pure nothrow {
        return s == ActivityStatus.created || s == ActivityStatus.released;
    }

    /// Locked and closed projects are frozen with everything that belongs to them.
    static bool isFrozen(ProjectStatus s) pure nothrow {
        return s == ProjectStatus.locked || s == ProjectStatus.closed;
    }

    /// Planned date of the object passed although it is not finished. A date is due at the end of the day (UTC).
    static bool isOverdue(T)(const ref T item, long nowUnix) pure nothrow {
        static if (is(T == Milestone))
            return !item.isReached && dayPassed(item.plannedDate, nowUnix);
        else
            return isOpen(item.status) && dayPassed(item.plannedFinishDate, nowUnix);
    }

    // --- Progress -----------------------------------------------------------------------------------------------

    /// Remaining work of an activity in hours.
    static double remainingWork(const ref NetworkActivity a) pure nothrow {
        return isOpen(a.status) ? max(0.0, a.plannedWork - a.actualWork) : 0.0;
    }

    /// Progress of an activity: 100 % once confirmed, before that at most 99 % of the planned work.
    static double progressOf(const ref NetworkActivity a) pure nothrow {
        if (!isOpen(a.status)) return 100;
        if (a.plannedWork <= 0) return 0;
        return min(99.0, round(100 * a.actualWork / a.plannedWork));
    }

    /// Progress of a set of activities, weighted by the planned work (equal weights without planned work).
    static double progressOf(const NetworkActivity[] activities) pure nothrow {
        if (!activities.length) return 0;
        double planned = 0, weighted = 0, plain = 0;
        foreach (ref a; activities) {
            planned += a.plannedWork;
            weighted += a.plannedWork * progressOf(a);
            plain += progressOf(a);
        }
        return round(planned > 0 ? weighted / planned : plain / activities.length);
    }

    // --- Costs and budgets --------------------------------------------------------------------------------------

    /// Amounts are kept to the cent; sums are rounded so that they can be compared.
    static double cents(double v) pure nothrow {
        return isNaN(v) ? 0 : round(v * 100) / 100;
    }

    static double currentBudget(const ref ProjectBudget b) pure nothrow {
        return cents(b.originalBudget + b.supplementBudget - b.returnBudget + b.transferBudget);
    }

    /// Costs that consume budget.
    static double assigned(const ref ProjectCost c) pure nothrow {
        return c.actualCost + c.committedCost;
    }

    /// Released budgets count, also while they are locked against further postings.
    static bool isEffective(const ref ProjectBudget b) pure nothrow {
        return b.status == BudgetStatus.released || b.status == BudgetStatus.locked;
    }

    /// Total budget of a project: its project level budgets; budgets of WBS elements distribute them and only
    /// count when there is no project level budget.
    static double totalBudget(const ProjectBudget[] budgets) pure nothrow {
        double project = 0, elements = 0;
        bool found;
        foreach (ref b; budgets) {
            if (!isEffective(b)) continue;
            if (b.wbsElementId.length) elements += currentBudget(b);
            else {
                project += currentBudget(b);
                found = true;
            }
        }
        return cents(found ? project : elements);
    }

    /// Consumption in percent (0 without a budget).
    static double usage(double assigned, double budget) pure nothrow {
        return budget > 0 ? round(1000 * assigned / budget) / 10 : 0;
    }

    static BudgetHealth health(double assigned, double budget) pure nothrow {
        if (budget <= 0) return BudgetHealth.none;
        if (cents(assigned) > cents(budget)) return BudgetHealth.exceeded;
        return 100 * assigned / budget >= budgetWarningPercent ? BudgetHealth.warning : BudgetHealth.ok;
    }

    /// The day of an ISO date has passed (a date is due at the end of the day, UTC).
    private static bool dayPassed(string date, long nowUnix) pure nothrow {
        immutable due = isoToUnix(date);
        return due != long.min && due + 86_399 < nowUnix;
    }
}

/// Entries of a list field: separated by ',', ';' or a line break; a JSON array of strings is accepted as well.
string[] splitList(string text) pure {
    string[] result;
    string current;
    void add() {
        auto s = current.strip;
        if (s.length && !result.canFind(s)) result ~= s;
        current = null;
    }
    foreach (char c; text) {
        if (c == ',' || c == ';' || c == '\n') add();
        else if (c != '[' && c != ']' && c != '"') current ~= c;
    }
    add();
    return result;
}

unittest {
    assert(splitList(" a, b;c\nb") == ["a", "b", "c"]);
    assert(splitList(`["A-1","A-2"]`) == ["A-1", "A-2"] && splitList("").length == 0);

    // progress
    NetworkActivity a, b;
    a.plannedWork = 100;
    a.actualWork = 50;
    b.plannedWork = 300;
    assert(PsEngine.progressOf(a) == 50 && PsEngine.remainingWork(a) == 50);
    a.actualWork = 180;                                                   // more work than planned is not "done"
    assert(PsEngine.progressOf(a) == 99 && PsEngine.remainingWork(a) == 0);
    a.status = ActivityStatus.confirmed;
    assert(PsEngine.progressOf(a) == 100);
    assert(PsEngine.progressOf([a, b]) == 25);                            // weighted by the planned work
    assert(PsEngine.progressOf(null) == 0);

    // schedule
    b.plannedFinishDate = "2026-12-05";
    assert(!PsEngine.isOverdue(b, isoToUnix("2026-12-05T20:00:00Z")));
    assert(PsEngine.isOverdue(b, isoToUnix("2026-12-06T00:00:00Z")));
    b.status = ActivityStatus.confirmed;
    assert(!PsEngine.isOverdue(b, isoToUnix("2026-12-06T00:00:00Z")));
    Milestone m;
    m.plannedDate = "2026-12-05";
    assert(PsEngine.isOverdue(m, isoToUnix("2026-12-06T00:00:00Z")));
    m.isReached = true;
    assert(!PsEngine.isOverdue(m, isoToUnix("2026-12-06T00:00:00Z")));

    // budgets
    ProjectBudget p, w;
    p.originalBudget = 1000;
    p.supplementBudget = 200;
    p.returnBudget = 50;
    p.transferBudget = -150;
    assert(PsEngine.currentBudget(p) == 1000);
    w.originalBudget = 400;
    w.wbsElementId = "W1";
    w.status = BudgetStatus.released;
    assert(PsEngine.totalBudget([p, w]) == 400);                          // the project budget is not released yet
    p.status = BudgetStatus.released;
    assert(PsEngine.totalBudget([p, w]) == 1000);
    assert(PsEngine.health(890, 1000) == BudgetHealth.ok && PsEngine.health(900, 1000) == BudgetHealth.warning);
    assert(PsEngine.health(1000, 1000) == BudgetHealth.warning && PsEngine.health(1000.01, 1000) == BudgetHealth.exceeded);
    assert(PsEngine.health(5, 0) == BudgetHealth.none && PsEngine.usage(455, 1000) == 45.5);
    assert(PsEngine.cents(0.1 + 0.2) == 0.3);
}
