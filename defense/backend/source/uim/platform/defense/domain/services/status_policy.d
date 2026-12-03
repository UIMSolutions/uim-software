/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.defense.domain.entities;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.exceptions;
import uim.platform.defense.domain.types;

@safe:

/// Lifecycle rules: which status changes are allowed, which require the Approve scope.
struct StatusPolicy {
    /// Allowed mission transitions (disconnected operations may happen at any active stage).
    static bool allowed(MissionStatus from, MissionStatus to) pure {
        if (from == to) return true;
        with (MissionStatus) final switch (from) {
        case planned:      return [preparing, cancelled].canFind(to);
        case preparing:    return [ready, planned, cancelled].canFind(to);
        case ready:        return [deploying, preparing, cancelled].canFind(to);
        case deploying:    return [inOperation, disconnected, cancelled].canFind(to);
        case inOperation:  return [redeploying, disconnected, completed].canFind(to);
        case redeploying:  return [inOperation, disconnected, completed].canFind(to);
        case disconnected: return [syncing].canFind(to);
        case syncing:      return [inOperation, redeploying, deploying, completed].canFind(to);
        case completed:    return false;
        case cancelled:    return false;
        }
    }

    /// Terminal states for the remaining lifecycles.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ExerciseStatus) || is(E == RedeploymentStatus) || is(E == MaintenanceTaskStatus))
            return status == E.completed || status == E.cancelled;
        else static if (is(E == BudgetTriggerStatus))
            return status == E.executed || status == E.cancelled;
        else static if (is(E == MissionStatus))
            return status == E.completed || status == E.cancelled;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope.
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == RedeploymentStatus))
            return status == E.approved;
        else static if (is(E == BudgetTriggerStatus))
            return status == E.approved || status == E.executed;
        else
            return false;
    }

    /// Checks a status change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            if (before.status == after.status)
                return;
            static if (is(E == MissionStatus)) {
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

    /// Checks the initial status of a newly created entity.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(MissionStatus.planned, MissionStatus.preparing));
    assert(!StatusPolicy.allowed(MissionStatus.planned, MissionStatus.inOperation));
    assert(!StatusPolicy.allowed(MissionStatus.completed, MissionStatus.planned));
    assert(StatusPolicy.isTerminal(BudgetTriggerStatus.executed));
    assert(StatusPolicy.needsApproval(RedeploymentStatus.approved));

    Principal planner;
    planner.userId = "u1";
    planner.scopes = [Scope.Display, Scope.Edit];
    RedeploymentOrder a, b;
    b.status = RedeploymentStatus.approved;
    bool denied;
    try StatusPolicy.check(a, b, planner); catch (AccessDeniedException) denied = true;
    assert(denied);
}
