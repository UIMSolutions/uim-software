/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.application.usecases.ps_operations;

import std.algorithm : all, canFind, filter, map, sort, sum;
import std.array : array, join;
import std.conv : to;
import std.format : format;
import std.string : strip;
import std.traits : EnumMembers, FieldNameTuple, hasUDA;
import vibe.data.json : Json;
import uim.platform.ps.application.dtos;
import uim.platform.ps.application.services;
import uim.platform.ps.domain;
import uim.platform.ps.ports;

@safe:

/// Repositories the project operations read from and post to.
struct PsSources {
    IRepository!Project projects;
    IRepository!WBSElement elements;
    IRepository!NetworkActivity activities;
    IRepository!Milestone milestones;
    IRepository!ProjectCost costs;
    IRepository!ProjectBudget budgets;

    /// Repository of an entity.
    auto of(T)() {
        static if (is(T == Project)) return projects;
        else static if (is(T == WBSElement)) return elements;
        else static if (is(T == NetworkActivity)) return activities;
        else static if (is(T == Milestone)) return milestones;
        else static if (is(T == ProjectCost)) return costs;
        else static if (is(T == ProjectBudget)) return budgets;
        else static assert(0, T.stringof ~ " is not a business entity");
    }

    /// Objects of one project.
    T[] ofProject(T)(TenantId tenant, string projectId) {
        T[] items;
        foreach (item; of!T.findAll(tenant))
            if (item.projectId == projectId) items ~= item;
        return items;
    }
}

/// Number field of an object.
template numberFieldOf(T) {
    static if (is(T == Project)) enum numberFieldOf = "projectDefinition";
    else static if (is(T == WBSElement)) enum numberFieldOf = "wbsCode";
    else static if (is(T == NetworkActivity)) enum numberFieldOf = "activityNumber";
    else static if (is(T == Milestone)) enum numberFieldOf = "milestoneNumber";
    else static if (is(T == ProjectCost)) enum numberFieldOf = "documentNumber";
    else enum numberFieldOf = "id";
}

/// Number of an object (its key if it has none).
string numberOf(T)(const ref T item) {
    immutable number = __traits(getMember, item, numberFieldOf!T);
    return number.length ? number : item.id;
}

/// Amount in texts: two decimals.
string amountText(double v) {
    return format("%.2f", v);
}

/// Called for an object that became overdue; `manager` is the user name of the project manager.
alias OverdueHandler = void delegate(TenantId tenant, string entitySet, string id, string number, string name,
    string manager) @safe;

/// Project management across the objects:
///
/// * derivations and rules checked before a change is saved: unique numbers, a consistent and acyclic work breakdown
///   structure and network, frozen (locked, closed) projects, the currency of the project, budget availability;
/// * roll-ups maintained by the system: costs and progress of activities, WBS elements and the project, budget
///   consumption and budget health;
/// * queries: project structure and cost report;
/// * housekeeping: overdue flags.
class PsOperationsUseCase {
    private PsSources src;
    private IClock clock;
    private IEventPublisher publisher;

    this(PsSources src, IClock clock, IEventPublisher publisher) {
        this.src = src;
        this.clock = clock;
        this.publisher = publisher;
    }

    // --- Rules shared by the objects ------------------------------------------------------------------------------

    /// Numbers are stored without surrounding blanks; milestones and cost records default to their key.
    void numberDerivation(T)(const ref Principal actor, const ref T before, ref T item) {
        enum field = numberFieldOf!T;
        static if (field != "id") {
            auto value = __traits(getMember, item, field).strip;
            static if (is(T == Milestone) || is(T == ProjectCost))
                if (!value.length) value = item.id;
            __traits(getMember, item, field) = value;
        }
    }

    /// Project definitions are unique per tenant; WBS codes, activity and milestone numbers within their project.
    /// Cost documents have several lines and may repeat.
    void numberRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        static if (numberFieldOf!T != "id" && !is(T == ProjectCost)) {
            immutable number = numberOf(item);
            if (before.id.length && numberOf(before) == number) return;
            foreach (other; src.of!T.findAll(item.tenantId)) {
                static if (!is(T == Project))
                    if (other.projectId != item.projectId) continue;
                if (other.id != item.id && numberOf(other) == number)
                    throw new ConflictException("error.duplicateKey", [T.entitySet, number]);
            }
        }
    }

    /// Objects stay in their project, and a locked or closed project keeps its objects as they are.
    void projectRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        if (before.id.length && before.projectId != item.projectId)
            throw new ValidationException([FieldError("projectId", "validation.projectFixed")]);
        requireOpenProject(item.tenantId, item.projectId);
    }

    /// Objects of a locked or closed project cannot be deleted.
    void removalRule(T)(const ref Principal actor, const ref T item) {
        static if (is(T == Project)) {
            if (PsEngine.isFrozen(item.status))
                throw new ConflictException("error.projectFrozen", [numberOf(item), item.status.to!string]);
        } else {
            requireOpenProject(item.tenantId, item.projectId);
        }
        static if (is(T == ProjectBudget))
            if (PsEngine.isEffective(item))
                throw new ConflictException("error.budgetReleased", [item.id]);
        static if (is(T == ProjectCost))
            requireOpenAssignment(item);
    }

    /// Without the Edit scope the project team only confirms work and reports milestones; planning data stays.
    void teamRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        if (actor.has(Scope.Edit)) return;
        static foreach (name; FieldNameTuple!T) {{
            alias member = __traits(getMember, T, name);
            static if (!hasUDA!(member, System) && !T.teamFields.canFind(name)
                    && !["id", "tenantId", "createdBy", "createdAt", "modifiedBy", "modifiedAt"].canFind(name))
                if (__traits(getMember, before, name) != __traits(getMember, item, name))
                    throw new AccessDeniedException("Edit");
        }}
    }

    private void requireOpenProject(TenantId tenant, string projectId) {
        Project p;
        if (src.projects.tryFind(tenant, projectId, p) && PsEngine.isFrozen(p.status))
            throw new ConflictException("error.projectFrozen", [numberOf(p), p.status.to!string]);
    }

    private Project projectOf(T)(const ref T item) {
        Project p;
        src.projects.tryFind(item.tenantId, item.projectId, p);
        return p;
    }

    /// The WBS element and the activity an object is assigned to belong to the same project.
    private void checkAssignment(T)(const ref T item, ref FieldError[] errors) {
        WBSElement w;
        if (item.wbsElementId.length && src.elements.tryFind(item.tenantId, item.wbsElementId, w) && w.projectId != item.projectId)
            errors ~= FieldError("wbsElementId", "validation.otherProject", [numberOf(w)]);
        static if (__traits(hasMember, T, "activityId")) {
            NetworkActivity a;
            if (item.activityId.length && src.activities.tryFind(item.tenantId, item.activityId, a)) {
                if (a.projectId != item.projectId)
                    errors ~= FieldError("activityId", "validation.otherProject", [numberOf(a)]);
                else if (a.wbsElementId.length && a.wbsElementId != item.wbsElementId)
                    errors ~= FieldError("wbsElementId", "validation.activityElement", [numberOf(a)]);
            }
        }
    }

    /// WBS element of the activity, unless one was entered.
    private void deriveElement(T)(const ref T before, ref T item) {
        if (!item.activityId.length) return;
        if (item.wbsElementId.length && (item.activityId == before.activityId || item.wbsElementId != before.wbsElementId))
            return;
        NetworkActivity a;
        if (src.activities.tryFind(item.tenantId, item.activityId, a)) item.wbsElementId = a.wbsElementId;
    }

    // --- Project ------------------------------------------------------------------------------------------------

    void projectDerivation(const ref Principal actor, const ref Project before, ref Project p) {
        p.projectManager = p.projectManager.strip;
        p.overdue = PsEngine.isOverdue(p, clock.nowUnix());
    }

    /// The currency is fixed once amounts are posted, unlocking returns to the status before the lock, and a
    /// project is closed only when nothing in it is open any more.
    void projectStatusRule(const ref Principal actor, const ref Project before, const ref Project p) {
        if (!before.id.length) return;
        if (p.currency != before.currency && (src.ofProject!ProjectCost(p.tenantId, p.id).length
                || src.ofProject!ProjectBudget(p.tenantId, p.id).length))
            throw new ConflictException("error.currencyInUse", [numberOf(p), before.currency]);
        if (p.status == before.status) return;
        if (before.status == ProjectStatus.locked) {
            immutable origin = before.releasedAt.length ? ProjectStatus.released : ProjectStatus.created;
            if (p.status != origin)
                throw new ConflictException("error.transition", [before.status.to!string, p.status.to!string]);
        }
        if (p.status == ProjectStatus.closed) {
            foreach (w; src.ofProject!WBSElement(p.tenantId, p.id))
                if (PsEngine.isOpen(w.status)) throw new ConflictException("error.stillOpen", [numberOf(p), numberOf(w)]);
            foreach (a; src.ofProject!NetworkActivity(p.tenantId, p.id))
                if (PsEngine.isOpen(a.status)) throw new ConflictException("error.stillOpen", [numberOf(p), numberOf(a)]);
        }
    }

    // --- WBS elements -------------------------------------------------------------------------------------------

    /// Level in the hierarchy, currency of the project, overdue flag.
    void elementDerivation(const ref Principal actor, const ref WBSElement before, ref WBSElement w) {
        w.level = levelOf(w);
        w.currency = projectOf(w).currency;
        w.overdue = PsEngine.isOverdue(w, clock.nowUnix());
    }

    private int levelOf(const ref WBSElement w) {
        int level = 1;
        bool[string] seen = [w.id: true];
        string current = w.parentId;
        while (current.length && current !in seen) {
            seen[current] = true;
            WBSElement p;
            if (!src.elements.tryFind(w.tenantId, current, p)) break;
            level++;
            current = p.parentId;
        }
        return level;
    }

    /// The superior element belongs to the same project, is not closed and is not below the element itself.
    /// Elements are released with their project and closed after everything below them.
    void elementRule(const ref Principal actor, const ref WBSElement before, const ref WBSElement w) {
        if (w.parentId.length && w.parentId != before.parentId) {
            WBSElement parent;
            if (src.elements.tryFind(w.tenantId, w.parentId, parent)) {
                if (parent.projectId != w.projectId)
                    throw new ValidationException([FieldError("parentId", "validation.otherProject", [numberOf(parent)])]);
                if (parent.status == WBSElementStatus.closed)
                    throw new ValidationException([FieldError("parentId", "validation.closed", [numberOf(parent)])]);
            }
            bool[string] seen;
            string current = w.parentId;
            while (current.length && current !in seen) {
                if (current == w.id) throw new ValidationException([FieldError("parentId", "validation.cycle")]);
                seen[current] = true;
                WBSElement p;
                if (!src.elements.tryFind(w.tenantId, current, p)) break;
                current = p.parentId;
            }
        }
        if (w.status == before.status && before.id.length) return;
        if (w.status == WBSElementStatus.released) requireReleased(projectOf(w));
        if (w.status == WBSElementStatus.closed) {
            auto elements = src.ofProject!WBSElement(w.tenantId, w.projectId);
            auto below = subtree(elements, w.id);
            foreach (ref e; elements)
                if (e.id != w.id && e.id in below && e.status != WBSElementStatus.closed)
                    throw new ConflictException("error.stillOpen", [numberOf(w), numberOf(e)]);
            foreach (a; src.ofProject!NetworkActivity(w.tenantId, w.projectId))
                if (a.wbsElementId in below && PsEngine.isOpen(a.status))
                    throw new ConflictException("error.stillOpen", [numberOf(w), numberOf(a)]);
        }
    }

    private static void requireReleased(const Project p) {
        if (p.id.length && p.status != ProjectStatus.released)
            throw new ConflictException("error.projectNotReleased", [numberOf(p), p.status.to!string]);
    }

    /// Keys of an element and of all elements below it.
    private static bool[string] subtree(const WBSElement[] elements, string rootId) {
        string[][string] children;
        foreach (ref e; elements) children[e.parentId] ~= e.id;
        bool[string] keys;
        string[] open = [rootId];
        while (open.length) {
            immutable current = open[$ - 1];
            open = open[0 .. $ - 1];
            if (current in keys) continue;
            keys[current] = true;
            open ~= children.get(current, null);
        }
        return keys;
    }

    // --- Network activities -------------------------------------------------------------------------------------

    /// Remaining work, progress, currency and overdue flag; the predecessors as a clean list.
    void activityDerivation(const ref Principal actor, const ref NetworkActivity before, ref NetworkActivity a) {
        a.predecessors = splitList(a.predecessors).join(", ");
        a.remainingWork = PsEngine.remainingWork(a);
        a.progress = PsEngine.progressOf(a);
        a.currency = projectOf(a).currency;
        a.overdue = PsEngine.isOverdue(a, clock.nowUnix());
    }

    /// The activity and its predecessors belong to one project and form no cycle; work is confirmed after release.
    void activityRule(const ref Principal actor, const ref NetworkActivity before, const ref NetworkActivity a) {
        FieldError[] errors;
        checkAssignment(a, errors);
        if (a.wbsElementId.length && a.wbsElementId != before.wbsElementId) {
            WBSElement w;
            if (src.elements.tryFind(a.tenantId, a.wbsElementId, w) && w.status == WBSElementStatus.closed)
                errors ~= FieldError("wbsElementId", "validation.closed", [numberOf(w)]);
        }
        if (a.actualWork > 0 && a.status == ActivityStatus.created)
            errors ~= FieldError("actualWork", "validation.activityNotReleased");
        if (a.predecessors != before.predecessors && a.predecessors.length) {
            NetworkActivity[string] known;
            foreach (x; src.ofProject!NetworkActivity(a.tenantId, a.projectId)) known[x.id] = x;
            auto wanted = splitList(a.predecessors);
            foreach (key; wanted)
                if (key != a.id && key !in known)
                    errors ~= FieldError("predecessors", "validation.predecessor", [key]);
            bool[string] seen;
            auto open = wanted.dup;
            while (open.length) {
                immutable current = open[$ - 1];
                open = open[0 .. $ - 1];
                if (current == a.id) {
                    errors ~= FieldError("predecessors", "validation.cycle");
                    break;
                }
                if (current in seen) continue;
                seen[current] = true;
                if (auto x = current in known) open ~= splitList(x.predecessors);
            }
        }
        if (errors.length) throw new ValidationException(errors);
        if (a.status == ActivityStatus.released && before.status != ActivityStatus.released) requireReleased(projectOf(a));
    }

    /// True if an activity names the given one as predecessor (reference check before deletion).
    bool isPredecessor(TenantId tenant, string id) {
        foreach (a; src.activities.findAll(tenant))
            if (splitList(a.predecessors).canFind(id)) return true;
        return false;
    }

    // --- Milestones ---------------------------------------------------------------------------------------------

    /// A reached milestone gets the date of today unless one was entered; resetting it clears the date.
    void milestoneDerivation(const ref Principal actor, const ref Milestone before, ref Milestone m) {
        deriveElement(before, m);
        if (!m.currency.length) m.currency = projectOf(m).currency;
        if (m.isReached && !m.actualDate.length) m.actualDate = clock.nowIso()[0 .. 10];
        if (!m.isReached && before.isReached && m.actualDate == before.actualDate) m.actualDate = "";
        m.overdue = PsEngine.isOverdue(m, clock.nowUnix());
    }

    void milestoneRule(const ref Principal actor, const ref Milestone before, const ref Milestone m) {
        FieldError[] errors;
        checkAssignment(m, errors);
        if (!m.isReached && m.actualDate.length) errors ~= FieldError("actualDate", "validation.notReached");
        if (errors.length) throw new ValidationException(errors);
    }

    // --- Costs --------------------------------------------------------------------------------------------------

    /// Posting date, fiscal year, period, WBS element and currency default from what is known.
    void costDerivation(const ref Principal actor, const ref ProjectCost before, ref ProjectCost c) {
        deriveElement(before, c);
        if (!c.currency.length) c.currency = projectOf(c).currency;
        if (!c.postingDate.length) c.postingDate = clock.nowIso()[0 .. 10];
        immutable moved = before.id.length && c.postingDate != before.postingDate;
        if (c.postingDate.length >= 7) {
            if (!c.fiscalYear.length || (moved && c.fiscalYear == before.fiscalYear)) c.fiscalYear = c.postingDate[0 .. 4];
            if (!c.period.length || (moved && c.period == before.period)) c.period = c.postingDate[5 .. 7];
        }
        c.remainingCost = PsEngine.cents(c.plannedCost - c.actualCost - c.committedCost);
        if (c.remainingCost < 0) c.remainingCost = 0;
    }

    /// Costs are kept in the currency of the project, on open objects; actual and committed costs need a released
    /// project and, with active budget control, enough released budget.
    void costRule(const ref Principal actor, const ref ProjectCost before, const ref ProjectCost c) {
        FieldError[] errors;
        auto project = projectOf(c);
        checkAssignment(c, errors);
        if (c.currency != project.currency)
            errors ~= FieldError("currency", "validation.projectCurrency", [project.currency]);
        if (errors.length) throw new ValidationException(errors);
        if (before.id.length) requireOpenAssignment(before);
        requireOpenAssignment(c);

        immutable posted = c.actualCost != before.actualCost || c.committedCost != before.committedCost;
        if (posted && project.status == ProjectStatus.created)
            throw new ConflictException("error.projectNotReleased", [numberOf(project), project.status.to!string]);
        checkAvailability(project, before, c);
    }

    private void requireOpenAssignment(const ref ProjectCost c) {
        WBSElement w;
        if (c.wbsElementId.length && src.elements.tryFind(c.tenantId, c.wbsElementId, w) && w.status == WBSElementStatus.closed)
            throw new ConflictException("error.immutable", [WBSElement.entitySet, numberOf(w), w.status.to!string]);
        NetworkActivity a;
        if (c.activityId.length && src.activities.tryFind(c.tenantId, c.activityId, a) && a.status == ActivityStatus.closed)
            throw new ConflictException("error.immutable", [NetworkActivity.entitySet, numberOf(a), a.status.to!string]);
    }

    /// Availability control. Locked budgets accept no additional costs at all; released ones only up to their
    /// amount when the project has budget control switched on.
    private void checkAvailability(const ref Project project, const ref ProjectCost before, const ref ProjectCost c) {
        auto elements = src.ofProject!WBSElement(c.tenantId, c.projectId);
        foreach (b; src.ofProject!ProjectBudget(c.tenantId, c.projectId)) {
            if (!PsEngine.isEffective(b)) continue;
            auto keys = subtree(elements, b.wbsElementId);
            if (!consumes(c, b, keys)) continue;
            immutable old = before.id.length && consumes(before, b, keys) ? PsEngine.assigned(before) : 0.0;
            if (PsEngine.cents(PsEngine.assigned(c)) <= PsEngine.cents(old)) continue;
            if (b.status == BudgetStatus.locked)
                throw new ConflictException("error.budgetLocked", [b.id]);
            if (!project.budgetControlActive) continue;
            immutable available = PsEngine.cents(PsEngine.currentBudget(b) - assignedTo(b, elements, c.id));
            if (PsEngine.cents(PsEngine.assigned(c)) > available)
                throw new ConflictException("error.budgetExceeded", [b.id, amountText(available), b.currency]);
        }
    }

    /// A budget covers the costs of its WBS element and of those below it (all costs of the project without an
    /// element) in its fiscal year (all years without one).
    private static bool consumes(const ref ProjectCost c, const ref ProjectBudget b, const bool[string] keys) {
        return (!b.wbsElementId.length || c.wbsElementId in keys) && (!b.fiscalYear.length || b.fiscalYear == c.fiscalYear);
    }

    /// Actual and committed costs covered by a budget, optionally without one cost record.
    private double assignedTo(const ref ProjectBudget b, const WBSElement[] elements, string exceptCost = "") {
        return assignedTo(b, elements, src.ofProject!ProjectCost(b.tenantId, b.projectId), exceptCost);
    }

    private static double assignedTo(const ref ProjectBudget b, const WBSElement[] elements, const ProjectCost[] costs,
            string exceptCost = "") {
        auto keys = subtree(elements, b.wbsElementId);
        double total = 0;
        foreach (ref c; costs)
            if (c.id != exceptCost && consumes(c, b, keys)) total += PsEngine.assigned(c);
        return PsEngine.cents(total);
    }

    // --- Budgets ------------------------------------------------------------------------------------------------

    /// Current, assigned and available budget.
    void budgetDerivation(const ref Principal actor, const ref ProjectBudget before, ref ProjectBudget b) {
        if (!b.currency.length) b.currency = projectOf(b).currency;
        b.currentBudget = PsEngine.currentBudget(b);
        b.assignedBudget = assignedTo(b, src.ofProject!WBSElement(b.tenantId, b.projectId));
        b.availableBudget = PsEngine.cents(b.currentBudget - b.assignedBudget);
    }

    /// Budgets are kept in the currency of the project. From approval on their content belongs to the decision and
    /// only holders of the Approve scope change it.
    void budgetRule(const ref Principal actor, const ref ProjectBudget before, const ref ProjectBudget b) {
        FieldError[] errors;
        auto project = projectOf(b);
        checkAssignment(b, errors);
        if (b.currency != project.currency)
            errors ~= FieldError("currency", "validation.projectCurrency", [project.currency]);
        if (b.status != before.status && b.status != BudgetStatus.planned && b.currentBudget <= 0)
            errors ~= FieldError("originalBudget", "validation.budgetEmpty");
        if (errors.length) throw new ValidationException(errors);

        if (before.id.length && before.status != BudgetStatus.planned && !actor.has(Scope.Approve)) {
            static foreach (name; FieldNameTuple!ProjectBudget) {{
                alias member = __traits(getMember, ProjectBudget, name);
                static if (!hasUDA!(member, System) && !["status", "modifiedBy", "modifiedAt"].canFind(name))
                    if (__traits(getMember, before, name) != __traits(getMember, b, name))
                        throw new AccessDeniedException("Approve");
            }}
        }
    }

    // --- Roll-ups -----------------------------------------------------------------------------------------------

    /// Recomputes everything that depends on the objects of a project: costs of the activities, costs and progress
    /// of the WBS elements, consumption of the budgets, and the totals of the project. Changes are published as
    /// system postings. Closed objects keep their last values.
    void refreshProject(TenantId tenant, string projectId) {
        Project p;
        if (projectId.length && src.projects.tryFind(tenant, projectId, p)) rollUp(p, true);
    }

    /// Returns the number of updated objects. `live`: publish the postings and leave closed objects alone.
    private size_t rollUp(Project p, bool live) {
        size_t n;
        void put(T)(T before, T after) @safe {
            if (after == before) return;
            static if (__traits(hasMember, T, "status"))
                if (live && StatusPolicy.isTerminal(before.status)) return;
            if (live) post(before, after);
            else src.of!T.save(after);
            n++;
        }

        auto elements = src.ofProject!WBSElement(p.tenantId, p.id);
        auto activities = src.ofProject!NetworkActivity(p.tenantId, p.id);
        auto costs = src.ofProject!ProjectCost(p.tenantId, p.id);
        auto budgets = src.ofProject!ProjectBudget(p.tenantId, p.id);

        foreach (ref a; activities) {
            auto after = a;
            after.plannedCost = PsEngine.cents(costs.filter!((ref c) => c.activityId == a.id).map!(c => c.plannedCost).sum(0.0));
            after.actualCost = PsEngine.cents(costs.filter!((ref c) => c.activityId == a.id).map!(c => c.actualCost).sum(0.0));
            after.currency = p.currency;
            put(a, after);
        }
        foreach (ref w; elements) {
            auto after = w;
            auto keys = subtree(elements, w.id);
            double planned = 0, actual = 0;
            foreach (ref c; costs)
                if (c.wbsElementId in keys) {
                    planned += c.plannedCost;
                    actual += c.actualCost;
                }
            after.plannedCost = PsEngine.cents(planned);
            after.actualCost = PsEngine.cents(actual);
            after.progress = PsEngine.progressOf(activities.filter!((ref a) => (a.wbsElementId in keys) !is null).array);
            after.level = levelOf(w);
            after.currency = p.currency;
            put(w, after);
        }
        foreach (ref b; budgets) {
            auto after = b;
            after.currentBudget = PsEngine.currentBudget(b);
            after.assignedBudget = assignedTo(b, elements, costs);
            after.availableBudget = PsEngine.cents(after.currentBudget - after.assignedBudget);
            put(b, after);
        }
        auto after = p;
        after.progress = PsEngine.progressOf(activities);
        after.totalPlannedCost = PsEngine.cents(costs.map!(c => c.plannedCost).sum(0.0));
        after.totalActualCost = PsEngine.cents(costs.map!(c => c.actualCost).sum(0.0));
        after.totalCommittedCost = PsEngine.cents(costs.map!(c => c.committedCost).sum(0.0));
        after.totalBudget = PsEngine.totalBudget(budgets);
        immutable used = after.totalActualCost + after.totalCommittedCost;
        after.budgetUsage = PsEngine.usage(used, after.totalBudget);
        after.budgetHealth = PsEngine.health(used, after.totalBudget);
        put(p, after);
        return n;
    }

    /// Saves a system posting and publishes it like a change made by a user.
    private void post(T)(const T before, T after) {
        after.modifiedBy = systemActor;
        after.modifiedAt = clock.nowIso();
        src.of!T.save(after);
        static if (__traits(hasMember, T, "status"))
            immutable previousStatus = before.status.to!string;
        else
            immutable previousStatus = "";
        T old = before;
        publisher.publish(DomainEvent(T.entitySet ~ ".updated", after.tenantId, after.id, systemActor, after.modifiedAt,
            toJson(after), previousStatus, toJson(old)));
    }

    /// Recomputes the derived values of all objects of a tenant (after an import or a migration), also of closed
    /// ones. No events are published. Returns the number of updated objects.
    size_t recalculate(TenantId tenant) {
        Principal actor;
        actor.username = systemActor;
        actor.tenantId = tenant;
        size_t n;
        void refresh(T)(void delegate(ref T) @safe derive) @safe {
            foreach (item; src.of!T.findAll(tenant)) {
                T after = item;
                numberDerivation!T(actor, item, after);
                derive(after);
                if (after == item) continue;
                src.of!T.save(after);
                n++;
            }
        }
        refresh!Project((ref Project x) @safe { projectDerivation(actor, x, x); });
        refresh!WBSElement((ref WBSElement x) @safe { elementDerivation(actor, x, x); });
        refresh!NetworkActivity((ref NetworkActivity x) @safe { activityDerivation(actor, x, x); });
        refresh!Milestone((ref Milestone x) @safe { const Milestone none; milestoneDerivation(actor, none, x); });
        refresh!ProjectCost((ref ProjectCost x) @safe { const ProjectCost none; costDerivation(actor, none, x); });
        refresh!ProjectBudget((ref ProjectBudget x) @safe { budgetDerivation(actor, x, x); });
        foreach (p; src.projects.findAll(tenant)) n += rollUp(p, false);
        return n;
    }

    // --- Queries ------------------------------------------------------------------------------------------------

    private Project readProject(const ref Principal actor, string id) {
        requireScope(actor, Scope.Display);
        Project p;
        if (!src.projects.tryFind(actor.tenantId, id, p))
            throw new NotFoundException(Project.entitySet, id);
        return p;
    }

    /// Structure of a project, top down: { projectId, number, name, currency, count, entries: [{entitySet, id, number,
    /// name, depth, type, status, plannedStartDate, plannedFinishDate, progress, plannedCost, actualCost, overdue}] }.
    /// WBS elements are followed by their activities, milestones and sub-elements; objects without an element come last.
    Json structure(const ref Principal actor, string projectId) {
        auto p = readProject(actor, projectId);
        auto elements = src.ofProject!WBSElement(p.tenantId, p.id);
        auto activities = src.ofProject!NetworkActivity(p.tenantId, p.id);
        auto milestones = src.ofProject!Milestone(p.tenantId, p.id);
        elements.sort!((a, b) => a.wbsCode < b.wbsCode);
        activities.sort!((a, b) => a.activityNumber < b.activityNumber);
        milestones.sort!((a, b) => a.plannedDate != b.plannedDate ? a.plannedDate < b.plannedDate : a.id < b.id);

        auto entries = Json.emptyArray;
        bool[string] shown;
        void leaves(string elementId, long depth) @safe {
            foreach (ref a; activities) {
                if (a.wbsElementId != elementId) continue;
                auto j = entry(a, depth);
                j["type"] = a.activityType.to!string;
                j["status"] = a.status.to!string;
                j["plannedStartDate"] = a.plannedStartDate;
                j["plannedFinishDate"] = a.plannedFinishDate;
                j["progress"] = a.progress;
                j["plannedCost"] = a.plannedCost;
                j["actualCost"] = a.actualCost;
                entries ~= j;
            }
            foreach (ref m; milestones) {
                if (m.wbsElementId != elementId) continue;
                auto j = entry(m, depth);
                j["type"] = jsonName(m.category.to!string);
                j["status"] = m.isReached ? "reached" : "";
                j["plannedStartDate"] = "";
                j["plannedFinishDate"] = m.plannedDate;
                j["progress"] = m.isReached ? 100 : 0;
                j["plannedCost"] = 0;
                j["actualCost"] = 0;
                entries ~= j;
            }
        }
        void walk(const ref WBSElement w, long depth) @safe {
            if (w.id in shown) return;
            shown[w.id] = true;
            auto j = entry(w, depth);
            j["type"] = w.elementType.to!string;
            j["status"] = w.status.to!string;
            j["plannedStartDate"] = w.plannedStartDate;
            j["plannedFinishDate"] = w.plannedFinishDate;
            j["progress"] = w.progress;
            j["plannedCost"] = w.plannedCost;
            j["actualCost"] = w.actualCost;
            entries ~= j;
            leaves(w.id, depth + 1);
            foreach (ref s; elements)
                if (s.parentId == w.id) walk(s, depth + 1);
        }
        foreach (ref w; elements)
            if (!w.parentId.length) walk(w, 0);
        leaves("", 0);

        auto j = Json.emptyObject;
        j["projectId"] = p.id;
        j["number"] = p.projectDefinition;
        j["name"] = p.name;
        j["currency"] = p.currency;
        j["count"] = cast(long) entries.length;
        j["entries"] = entries;
        return j;
    }

    private static Json entry(T)(const ref T item, long depth) {
        auto j = Json.emptyObject;
        j["entitySet"] = T.entitySet;
        j["id"] = item.id;
        j["number"] = numberOf(item);
        j["name"] = item.name;
        j["depth"] = depth;
        j["overdue"] = item.overdue;
        return j;
    }

    /// Costs of a project against its budget: { projectId, currency, budget, planned, actual, committed, available,
    /// usage, health, categories: [{costCategory, planned, actual, committed, remaining}], budgets: [...] }.
    Json costReport(const ref Principal actor, string projectId) {
        auto p = readProject(actor, projectId);
        auto costs = src.ofProject!ProjectCost(p.tenantId, p.id);
        auto categories = Json.emptyArray;
        foreach (category; EnumMembers!CostCategory) {
            double planned = 0, actual = 0, committed = 0, remaining = 0;
            bool any;
            foreach (ref c; costs) {
                if (c.costCategory != category) continue;
                any = true;
                planned += c.plannedCost;
                actual += c.actualCost;
                committed += c.committedCost;
                remaining += c.remainingCost;
            }
            if (any)
                categories ~= Json(["costCategory": Json(category.to!string), "planned": Json(PsEngine.cents(planned)),
                    "actual": Json(PsEngine.cents(actual)), "committed": Json(PsEngine.cents(committed)),
                    "remaining": Json(PsEngine.cents(remaining))]);
        }
        auto budgets = Json.emptyArray;
        foreach (b; src.ofProject!ProjectBudget(p.tenantId, p.id)) {
            WBSElement w;
            if (b.wbsElementId.length) src.elements.tryFind(p.tenantId, b.wbsElementId, w);
            budgets ~= Json(["entitySet": Json(ProjectBudget.entitySet), "id": Json(b.id), "wbsCode": Json(w.wbsCode),
                "fiscalYear": Json(b.fiscalYear), "current": Json(b.currentBudget), "assigned": Json(b.assignedBudget),
                "available": Json(b.availableBudget), "status": Json(b.status.to!string)]);
        }
        auto j = Json.emptyObject;
        j["projectId"] = p.id;
        j["currency"] = p.currency;
        j["budget"] = p.totalBudget;
        j["planned"] = p.totalPlannedCost;
        j["actual"] = p.totalActualCost;
        j["committed"] = p.totalCommittedCost;
        j["available"] = PsEngine.cents(p.totalBudget - p.totalActualCost - p.totalCommittedCost);
        j["usage"] = p.budgetUsage;
        j["health"] = p.budgetHealth.to!string;
        j["categories"] = categories;
        j["budgets"] = budgets;
        return j;
    }

    // --- Housekeeping -------------------------------------------------------------------------------------------

    /// Updates the overdue flags of a tenant; the handler is called for each object that became overdue.
    /// Returns their number.
    size_t housekeeping(TenantId tenant, OverdueHandler onOverdue) {
        size_t overdue;
        immutable now = clock.nowUnix();
        Project[string] projects;
        foreach (p; src.projects.findAll(tenant)) projects[p.id] = p;
        void check(T)() @safe {
            foreach (item; src.of!T.findAll(tenant)) {
                static if (is(T == Project)) auto project = item;
                else auto project = projects.get(item.projectId, Project.init);
                // nothing is due in a frozen project
                immutable due = !PsEngine.isFrozen(project.status) && PsEngine.isOverdue(item, now);
                if (item.overdue == due) continue;
                T after = item;
                after.overdue = due;
                after.modifiedBy = systemActor;
                after.modifiedAt = clock.nowIso();
                src.of!T.save(after);
                if (!due) continue;
                overdue++;
                if (onOverdue !is null)
                    onOverdue(tenant, T.entitySet, item.id, numberOf(item), item.name, project.projectManager);
            }
        }
        check!Project();
        check!WBSElement();
        check!NetworkActivity();
        check!Milestone();
        return overdue;
    }
}
