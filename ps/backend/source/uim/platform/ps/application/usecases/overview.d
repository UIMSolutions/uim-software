/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.ps.application.services;
import uim.platform.ps.application.usecases.ps_operations : PsSources, numberOf;
import uim.platform.ps.domain;
import uim.platform.ps.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// A situation that needs attention: launchpad card and attention tab of the notification center.
/// `entitySet`, `status` and `filter` (field=value) name the list report it opens.
struct Attention {
    string key;
    string entitySet;
    string status;
    string filter;
    string severity;    /// Error | Warning | Information (Fiori message types)
    string icon;        /// SAP icon
}

/// Situations in order of severity (mirrored by frontend/model/attention.js).
static immutable Attention[] attentionCatalog = [
    Attention("budgetExceeded", "projects", "", "budgetHealth=exceeded", "Error", "sap-icon://money-bills"),
    Attention("overdueProjects", "projects", "", "overdue=true", "Error", "sap-icon://project-definition-triangle-2"),
    Attention("overdueMilestones", "milestones", "", "overdue=true", "Warning", "sap-icon://flag"),
    Attention("overdueActivities", "network-activities", "", "overdue=true", "Warning", "sap-icon://lateness"),
    Attention("budgetCritical", "projects", "", "budgetHealth=warning", "Warning", "sap-icon://wallet"),
    Attention("projectsToRelease", "projects", "created", "", "Information", "sap-icon://accept"),
    Attention("budgetsToApprove", "budgets", "planned", "", "Information", "sap-icon://wallet"),
    Attention("budgetsToRelease", "budgets", "approved", "", "Information", "sap-icon://wallet"),
];

/// Project cockpit: tile KPIs, situations that need attention, finances per currency, projects by status and type,
/// upcoming milestones, decisions pending and the projects that need the most attention.
class OverviewUseCase {
    private KpiSource[] tiles;
    private PsSources src;
    private IClock clock;

    this(KpiSource[] tiles, PsSources src, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        immutable now = clock.nowUnix();

        auto tileArr = Json.emptyArray;
        foreach (t; tiles) {
            long total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; t.statusCounts(actor)) {
                if (status.length) byStatus[status] = cast(long) n;
                total += n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = byStatus;
            tileArr ~= tile;
        }

        auto projects = src.projects.findAll(tenant);
        auto active = projects.filter!((ref p) => PsEngine.isOpen(p.status)).array;
        auto activities = src.activities.findAll(tenant);
        auto milestones = src.milestones.findAll(tenant);
        auto budgets = src.budgets.findAll(tenant);

        double progress = 0, plannedWork = 0, actualWork = 0;
        foreach (ref p; active) progress += p.progress;
        foreach (ref a; activities) {
            plannedWork += a.plannedWork;
            actualWork += a.actualWork;
        }
        auto metrics = Json.emptyObject;
        metrics["activeProjects"] = cast(long) active.length;
        metrics["releasedProjects"] = cast(long) projects.count!((ref p) => p.status == ProjectStatus.released);
        metrics["overdueProjects"] = cast(long) projects.count!((ref p) => p.overdue);
        metrics["averageProgress"] = active.length ? progress / active.length : 0.0;
        metrics["openActivities"] = cast(long) activities.count!((ref a) => PsEngine.isOpen(a.status));
        metrics["overdueActivities"] = cast(long) activities.count!((ref a) => a.overdue);
        metrics["openMilestones"] = cast(long) milestones.count!((ref m) => !m.isReached);
        metrics["overdueMilestones"] = cast(long) milestones.count!((ref m) => m.overdue);
        metrics["plannedWork"] = plannedWork;
        metrics["actualWork"] = actualWork;
        metrics["budgetExceeded"] = cast(long) active.count!((ref p) => p.budgetHealth == BudgetHealth.exceeded);

        // Amounts of different currencies are never added up.
        struct Sums { double budget = 0, planned = 0, actual = 0, committed = 0; long projects; }
        Sums[string] perCurrency;
        foreach (ref p; active) {
            auto s = perCurrency.get(p.currency, Sums.init);
            s.budget += p.totalBudget;
            s.planned += p.totalPlannedCost;
            s.actual += p.totalActualCost;
            s.committed += p.totalCommittedCost;
            s.projects++;
            perCurrency[p.currency] = s;
        }
        auto currencies = perCurrency.keys;
        currencies.sort!((a, b) => perCurrency[a].projects != perCurrency[b].projects
            ? perCurrency[a].projects > perCurrency[b].projects : a < b);
        auto finances = Json.emptyArray;
        foreach (currency; currencies) {
            immutable s = perCurrency[currency];
            finances ~= Json(["currency": Json(currency), "projects": Json(s.projects), "budget": Json(PsEngine.cents(s.budget)),
                "planned": Json(PsEngine.cents(s.planned)), "actual": Json(PsEngine.cents(s.actual)),
                "committed": Json(PsEngine.cents(s.committed)), "usage": Json(PsEngine.usage(s.actual + s.committed, s.budget))]);
        }

        auto byStatus = Json.emptyArray;
        foreach (s; EnumMembers!ProjectStatus)
            byStatus ~= Json(["status": Json(s.to!string), "count": Json(cast(long) projects.count!((ref p) => p.status == s))]);
        auto byType = Json.emptyArray;
        foreach (t; EnumMembers!ProjectType)
            byType ~= Json(["projectType": Json(t.to!string), "count": Json(cast(long) active.count!((ref p) => p.projectType == t))]);

        // Decisions pending with the project manager, oldest first.
        string[string] projectNumbers;
        bool[string] frozen;
        foreach (ref p; projects) {
            projectNumbers[p.id] = p.projectDefinition;
            if (PsEngine.isFrozen(p.status)) frozen[p.id] = true;
        }
        Json[] pending;
        void addPending(string set, string id, string number, string name, string status, string since) @safe {
            auto j = Json.emptyObject;
            j["entitySet"] = set;
            j["id"] = id;
            j["number"] = number;
            j["name"] = name;
            j["status"] = status;
            j["since"] = since;
            immutable t = isoToUnix(since);
            j["waitingDays"] = t == long.min ? 0L : (now - t) / 86_400;
            pending ~= j;
        }
        foreach (ref p; projects)
            if (p.status == ProjectStatus.created || p.status == ProjectStatus.technically_completed)
                addPending(Project.entitySet, p.id, p.projectDefinition, p.name, p.status.to!string, p.modifiedAt);
        foreach (ref b; budgets)
            if ((b.status == BudgetStatus.planned || b.status == BudgetStatus.approved) && b.projectId !in frozen)
                addPending(ProjectBudget.entitySet, b.id, projectNumbers.get(b.projectId, b.projectId),
                    b.description.length ? b.description : b.id, b.status.to!string, b.modifiedAt);
        pending.sort!((a, b) @trusted => a["since"].get!string < b["since"].get!string);
        auto approvals = Json.emptyArray;
        foreach (j; pending.length > 8 ? pending[0 .. 8] : pending) approvals ~= j;

        // Open milestones by planned date, overdue ones first.
        auto next = milestones.filter!((ref m) => !m.isReached && m.plannedDate.length && m.projectId !in frozen).array;
        next.sort!((a, b) => a.plannedDate != b.plannedDate ? a.plannedDate < b.plannedDate : a.id < b.id);
        auto upcoming = Json.emptyArray;
        foreach (ref m; next.length > 6 ? next[0 .. 6] : next)
            upcoming ~= Json(["entitySet": Json(Milestone.entitySet), "id": Json(m.id), "number": Json(numberOf(m)),
                "name": Json(m.name), "project": Json(projectNumbers.get(m.projectId, m.projectId)),
                "plannedDate": Json(m.plannedDate), "overdue": Json(m.overdue), "billingAmount": Json(m.billingAmount),
                "currency": Json(m.currency)]);

        // Projects at risk: exceeded or critical budget, then overdue, then the highest consumption.
        auto hot = active.filter!((ref p) => p.budgetHealth >= BudgetHealth.warning || p.overdue).array;
        hot.sort!((a, b) => a.budgetHealth != b.budgetHealth ? a.budgetHealth > b.budgetHealth
            : a.overdue != b.overdue ? a.overdue
            : a.budgetUsage != b.budgetUsage ? a.budgetUsage > b.budgetUsage : a.projectDefinition < b.projectDefinition);
        auto hotspots = Json.emptyArray;
        foreach (ref p; hot.length > 6 ? hot[0 .. 6] : hot)
            hotspots ~= Json(["projectId": Json(p.id), "projectDefinition": Json(p.projectDefinition), "name": Json(p.name),
                "progress": Json(p.progress), "budgetUsage": Json(p.budgetUsage), "budgetHealth": Json(p.budgetHealth.to!string),
                "overdue": Json(p.overdue), "plannedFinishDate": Json(p.plannedFinishDate), "status": Json(p.status.to!string)]);

        // The counts match the lists the cards open.
        auto alerts = Json.emptyObject;
        alerts["budgetExceeded"] = cast(long) projects.count!((ref p) => p.budgetHealth == BudgetHealth.exceeded);
        alerts["overdueProjects"] = cast(long) projects.count!((ref p) => p.overdue);
        alerts["overdueMilestones"] = cast(long) milestones.count!((ref m) => m.overdue);
        alerts["overdueActivities"] = cast(long) activities.count!((ref a) => a.overdue);
        alerts["budgetCritical"] = cast(long) projects.count!((ref p) => p.budgetHealth == BudgetHealth.warning);
        alerts["projectsToRelease"] = cast(long) projects.count!((ref p) => p.status == ProjectStatus.created);
        alerts["budgetsToApprove"] = cast(long) budgets.count!((ref b) => b.status == BudgetStatus.planned);
        alerts["budgetsToRelease"] = cast(long) budgets.count!((ref b) => b.status == BudgetStatus.approved);

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = alerts;
        j["metrics"] = metrics;
        j["finances"] = finances;
        j["statuses"] = byStatus;
        j["types"] = byType;
        j["milestones"] = upcoming;
        j["approvals"] = approvals;
        j["hotspots"] = hotspots;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    /// Situations with a count (informational ones left out), most severe first: attention part of the
    /// notification center.
    Json attention(const ref Principal actor) {
        auto counts = overview(actor)["alerts"];
        auto items = Json.emptyArray;
        long total;
        foreach (a; attentionCatalog) {
            immutable n = counts[a.key].get!long;
            if (n <= 0 || a.severity == "Information") continue;
            auto j = Json.emptyObject;
            j["key"] = a.key;
            j["count"] = n;
            j["severity"] = a.severity;
            j["icon"] = a.icon;
            j["entitySet"] = a.entitySet;
            j["status"] = a.status;
            j["filter"] = a.filter;
            items ~= j;
            total += n;
        }
        auto j = Json.emptyObject;
        j["total"] = total;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }
}
