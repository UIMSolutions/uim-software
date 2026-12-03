/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.ewm.domain.entities;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.exceptions;
import uim.platform.ewm.domain.types;

@safe:

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// S&OP cycles, plans and scenarios follow explicit state machines; all other objects may move
/// freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// S&OP steps advance one step at a time; any open step may send the cycle back to an earlier step.
    static bool allowed(SopStep from, SopStep to) pure {
        if (from == to) return true;
        if (from == SopStep.closed) return false;
        return to == from + 1 || to < from;
    }

    /// Demand, supply and inventory plans: draft → in review → approved → released → archived.
    static bool allowed(PlanStatus from, PlanStatus to) pure {
        if (from == to) return true;
        with (PlanStatus) final switch (from) {
        case draft:    return [inReview, archived].canFind(to);
        case inReview: return [approved, draft].canFind(to);
        case approved: return [released, inReview].canFind(to);
        case released: return [archived].canFind(to);
        case archived: return false;
        }
    }

    static bool allowed(ScenarioStatus from, ScenarioStatus to) pure {
        if (from == to) return true;
        with (ScenarioStatus) final switch (from) {
        case draft:       return [simulated, discarded].canFind(to);
        case simulated:   return [underReview, draft, discarded].canFind(to);
        case underReview: return [adopted, simulated, discarded].canFind(to);
        case adopted:     return false;
        case discarded:   return false;
        }
    }

    /// Terminal states of the free-form lifecycles.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == PlanningAreaStatus))
            return status == E.retired;
        else static if (is(E == ResponseStatus))
            return status == E.released || status == E.rejected;
        else static if (is(E == WorkspaceStatus))
            return status == E.closed;
        else static if (is(E == PlanStatus))
            return status == E.archived;
        else static if (is(E == ScenarioStatus))
            return status == E.adopted || status == E.discarded;
        else static if (is(E == SopStep))
            return status == E.closed;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (planning sign-off).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == PlanStatus))
            return status == E.approved;
        else static if (is(E == ScenarioStatus))
            return status == E.adopted;
        else static if (is(E == SopStep))
            return status == E.closed;
        else
            return false;
    }

    /// Checks a status change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            if (before.status == after.status)
                return;
            static if (__traits(compiles, allowed(E.init, E.init))) {
                if (!allowed(before.status, after.status))
                    throw new ConflictException("error.transition", [before.status.to!string, after.status.to!string]);
            } else {
                if (isTerminal(before.status))
                    throw new ConflictException("error.transition", [before.status.to!string, after.status.to!string]);
            }
            if (needsApproval(after.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }

    /// Checks the initial status of a newly created entity: sign-off states cannot be skipped.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(SopStep.productReview, SopStep.demandReview));
    assert(StatusPolicy.allowed(SopStep.executiveReview, SopStep.supplyReview));   // send back
    assert(!StatusPolicy.allowed(SopStep.demandReview, SopStep.reconciliation));    // no skipping
    assert(!StatusPolicy.allowed(SopStep.closed, SopStep.executiveReview));
    assert(StatusPolicy.allowed(PlanStatus.inReview, PlanStatus.approved));
    assert(!StatusPolicy.allowed(PlanStatus.draft, PlanStatus.released));
    assert(!StatusPolicy.allowed(ScenarioStatus.draft, ScenarioStatus.adopted));
    assert(StatusPolicy.isTerminal(WorkspaceStatus.closed));
    assert(!StatusPolicy.isTerminal(ResponseStatus.confirmed));
    assert(StatusPolicy.needsApproval(SopStep.closed));

    Principal planner;
    planner.userId = "u1";
    planner.scopes = [Scope.Display, Scope.Edit];
    DemandPlan a, b;
    a.status = PlanStatus.inReview;
    b.status = PlanStatus.approved;
    bool denied;
    try StatusPolicy.check(a, b, planner); catch (AccessDeniedException) denied = true;
    assert(denied);

    Workspace w1, w2;
    w1.status = WorkspaceStatus.closed;
    w2.status = WorkspaceStatus.open;
    bool conflict;
    try StatusPolicy.check(w1, w2, planner); catch (ConflictException) conflict = true;
    assert(conflict);
}
