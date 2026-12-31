/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.ps.domain.entities;
import uim.platform.ps.domain.enumerations;
import uim.platform.ps.domain.exceptions;
import uim.platform.ps.domain.types;

@safe:

/// Objects that are frozen once they reached a terminal state.
enum isSealable(T) = __traits(hasMember, T, "status");

/// Scope needed to change objects of an entity set (Edit unless the entity names another).
template editScopeOf(T) {
    static if (__traits(hasMember, T, "editScope"))
        enum Scope editScopeOf = T.editScope;
    else
        enum Scope editScopeOf = Scope.Edit;
}

/// Scope needed to create objects of an entity set (the edit scope unless the entity names another).
template createScopeOf(T) {
    static if (__traits(hasMember, T, "createScope"))
        enum Scope createScopeOf = T.createScope;
    else
        enum Scope createScopeOf = editScopeOf!T;
}

/// Scope needed to delete objects of an entity set (the edit scope unless the entity names another).
template deleteScopeOf(T) {
    static if (__traits(hasMember, T, "deleteScope"))
        enum Scope deleteScopeOf = T.deleteScope;
    else
        enum Scope deleteScopeOf = editScopeOf!T;
}

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
struct StatusPolicy {
    static bool allowed(ProjectStatus from, ProjectStatus to) pure {
        if (from == to) return true;
        with (ProjectStatus) final switch (from) {
        case created:               return [released, locked].canFind(to);
        case released:              return [technically_completed, locked].canFind(to);
        case technically_completed: return [released, closed].canFind(to);
        case locked:                return [created, released].canFind(to);
        case closed:                return false;
        }
    }

    static bool allowed(WBSElementStatus from, WBSElementStatus to) pure {
        if (from == to) return true;
        with (WBSElementStatus) final switch (from) {
        case created:               return to == released;
        case released:              return to == technically_completed;
        case technically_completed: return [released, closed].canFind(to);
        case closed:                return false;
        }
    }

    static bool allowed(ActivityStatus from, ActivityStatus to) pure {
        if (from == to) return true;
        with (ActivityStatus) final switch (from) {
        case created:               return to == released;
        case released:              return to == confirmed;
        case confirmed:             return [released, technically_completed, closed].canFind(to);
        case technically_completed: return [confirmed, closed].canFind(to);
        case closed:                return false;
        }
    }

    static bool allowed(BudgetStatus from, BudgetStatus to) pure {
        if (from == to) return true;
        with (BudgetStatus) final switch (from) {
        case planned:  return to == approved;
        case approved: return [planned, released].canFind(to);
        case released: return to == locked;
        case locked:   return to == released;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == BudgetStatus))
            return false;
        else
            return status == E.closed;
    }

    /// Status changes that are decisions of the project manager (scope Approve): releasing, locking, unlocking,
    /// reopening and closing a project, and every step of a budget.
    static bool needsApproval(Q)(Q from, Q to) pure {
        alias E = Unqual!Q;
        static if (is(E == ProjectStatus))
            return to != E.technically_completed && from != to;
        else static if (is(E == BudgetStatus))
            return from != to;
        else
            return false;
    }

    /// Status changes that are planning work (scope Edit) although the project team may edit the object.
    static bool needsEdit(Q)(Q from, Q to) pure {
        alias E = Unqual!Q;
        static if (is(E == ActivityStatus))
            return from != to && !(from == E.released && to == E.confirmed);
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            // Closed objects are sealed; the content of a locked project is frozen until it is unlocked.
            immutable terminal = isTerminal(before.status);
            static if (is(T == Project))
                immutable locked = before.status == ProjectStatus.locked;
            else
                enum locked = false;
            if (before.id.length && (terminal || locked)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                a.status = b.status;
                if (a != b)
                    throw new ConflictException(terminal ? "error.immutable" : "error.locked",
                        [T.entitySet, before.id, before.status.to!string]);
            }
            if (before.status == after.status)
                return;
            if (!allowed(before.status, after.status))
                throw new ConflictException("error.transition", [before.status.to!string, after.status.to!string]);
            requireDecision(before.status, after.status, actor);
        }
    }

    /// Checks the initial status of a newly created entity: every object starts at the beginning of its lifecycle
    /// or, with the scope for that step, right after its first one (e.g. a migrated released project).
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (value.status == T.init.status) return;
            if (!allowed(T.init.status, value.status))
                throw new ConflictException("error.transition", [T.init.status.to!string, value.status.to!string]);
            requireDecision(T.init.status, value.status, actor);
        }
    }

    private static void requireDecision(Q)(Q from, Q to, const ref Principal actor) {
        if (needsApproval(from, to) && !actor.has(Scope.Approve))
            throw new AccessDeniedException("Approve");
        if (needsEdit(from, to) && !actor.has(Scope.Edit))
            throw new AccessDeniedException("Edit");
    }
}

unittest {
    assert(StatusPolicy.allowed(ProjectStatus.created, ProjectStatus.released));
    assert(!StatusPolicy.allowed(ProjectStatus.created, ProjectStatus.closed));
    assert(StatusPolicy.allowed(ProjectStatus.technically_completed, ProjectStatus.released));
    assert(!StatusPolicy.allowed(ActivityStatus.created, ActivityStatus.confirmed));
    assert(!StatusPolicy.allowed(BudgetStatus.planned, BudgetStatus.released));
    static assert(editScopeOf!NetworkActivity == Scope.Collaborate && deleteScopeOf!NetworkActivity == Scope.Edit);
    static assert(editScopeOf!Project == Scope.Edit && deleteScopeOf!ProjectCost == Scope.Edit);

    Principal member;
    member.userId = "u0";
    member.scopes = [Scope.Display, Scope.Collaborate];
    Principal planner = member;
    planner.scopes ~= Scope.Edit;
    Principal manager = planner;
    manager.scopes ~= Scope.Approve;

    static bool denied(T)(T before, T after, Principal actor) {
        try StatusPolicy.check(before, after, actor);
        catch (AccessDeniedException) return true;
        return false;
    }

    static bool conflict(T)(T before, T after, Principal actor) {
        try StatusPolicy.check(before, after, actor);
        catch (ConflictException) return true;
        return false;
    }

    // releasing a project is a decision, completing it is planning work
    Project p, q;
    p.id = "PRJ-1";
    q = p;
    q.status = ProjectStatus.released;
    assert(denied(p, q, planner) && !denied(p, q, manager));
    p.status = ProjectStatus.released;
    q.status = ProjectStatus.technically_completed;
    assert(!denied(p, q, planner));

    // a locked project keeps its content; unlocking needs Approve
    p.status = ProjectStatus.locked;
    q = p;
    q.name = "changed";
    assert(conflict(p, q, manager));
    q = p;
    q.status = ProjectStatus.released;
    assert(denied(p, q, planner) && !denied(p, q, manager) && !conflict(p, q, manager));

    // closed objects are sealed
    WBSElement w, v;
    w.id = "WBS-1";
    w.status = WBSElementStatus.closed;
    v = w;
    assert(!conflict(w, v, planner));
    v.name = "changed";
    assert(conflict(w, v, manager));

    // the team confirms released activities, everything else is planning
    NetworkActivity a, b;
    a.id = "ACT-1";
    b = a;
    b.status = ActivityStatus.released;
    assert(denied(a, b, member) && !denied(a, b, planner));
    a.status = ActivityStatus.released;
    b.status = ActivityStatus.confirmed;
    assert(!denied(a, b, member));

    // new objects cannot skip decisions
    ProjectBudget n;
    n.status = BudgetStatus.approved;
    bool rejected;
    try StatusPolicy.checkInitial(n, planner);
    catch (AccessDeniedException) rejected = true;
    assert(rejected);
    n.status = BudgetStatus.released;
    rejected = false;
    try StatusPolicy.checkInitial(n, manager);
    catch (ConflictException) rejected = true;
    assert(rejected);
}
