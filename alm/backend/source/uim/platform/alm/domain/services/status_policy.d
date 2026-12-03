/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.alm.domain.entities;
import uim.platform.alm.domain.enumerations;
import uim.platform.alm.domain.exceptions;
import uim.platform.alm.domain.types;

@safe:

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Solutions, releases and deployments follow explicit state machines; all other objects may move
/// freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// Solutions advance one stage at a time; any active stage may be retired.
    static bool allowed(SolutionStage from, SolutionStage to) pure {
        if (from == to) return true;
        if (from == SolutionStage.retire) return false;
        return to == from + 1 || to == SolutionStage.retire;
    }

    static bool allowed(ReleaseStatus from, ReleaseStatus to) pure {
        if (from == to) return true;
        with (ReleaseStatus) final switch (from) {
        case draft:      return [planned, archived].canFind(to);
        case planned:    return [inTest, draft, archived].canFind(to);
        case inTest:     return [approved, planned].canFind(to);
        case approved:   return [deployed, inTest].canFind(to);
        case deployed:   return [rolledBack, archived].canFind(to);
        case rolledBack: return [inTest, archived].canFind(to);
        case archived:   return false;
        }
    }

    static bool allowed(DeploymentStatus from, DeploymentStatus to) pure {
        if (from == to) return true;
        with (DeploymentStatus) final switch (from) {
        case scheduled: return [running, failed].canFind(to);
        case running:   return [succeeded, failed].canFind(to);
        case succeeded: return [reverted].canFind(to);
        case failed:    return [scheduled, reverted].canFind(to);
        case reverted:  return false;
        }
    }

    /// Terminal states of the free-form lifecycles.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ProjectStatus))
            return status == E.completed || status == E.cancelled;
        else static if (is(E == TaskStatus))
            return status == E.cancelled;
        else static if (is(E == TestPlanStatus))
            return status == E.archived;
        else static if (is(E == TestCaseStatus))
            return status == E.obsolete;
        else static if (is(E == DefectStatus))
            return status == E.closed;
        else static if (is(E == EnvironmentStatus))
            return status == E.decommissioned;
        else static if (is(E == AlertStatus))
            return status == E.closed;
        else static if (is(E == ReleaseStatus))
            return status == E.archived;
        else static if (is(E == DeploymentStatus))
            return status == E.reverted;
        else static if (is(E == SolutionStage))
            return status == E.retire;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (release quality gate,
    /// rollback and deployment revert).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ReleaseStatus))
            return status == E.approved || status == E.rolledBack;
        else static if (is(E == DeploymentStatus))
            return status == E.reverted;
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

    /// Checks the initial status of a newly created entity: approval states cannot be skipped.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(SolutionStage.explore, SolutionStage.design));
    assert(StatusPolicy.allowed(SolutionStage.build, SolutionStage.retire));
    assert(!StatusPolicy.allowed(SolutionStage.deploy, SolutionStage.build));
    assert(!StatusPolicy.allowed(SolutionStage.retire, SolutionStage.run));
    assert(StatusPolicy.allowed(ReleaseStatus.inTest, ReleaseStatus.approved));
    assert(!StatusPolicy.allowed(ReleaseStatus.draft, ReleaseStatus.deployed));
    assert(!StatusPolicy.allowed(DeploymentStatus.scheduled, DeploymentStatus.succeeded));
    assert(StatusPolicy.isTerminal(DefectStatus.closed));
    assert(!StatusPolicy.isTerminal(TaskStatus.done));
    assert(StatusPolicy.needsApproval(ReleaseStatus.approved));

    Principal contributor;
    contributor.userId = "u1";
    contributor.scopes = [Scope.Display, Scope.Edit];
    Release a, b;
    a.status = ReleaseStatus.inTest;
    b.status = ReleaseStatus.approved;
    bool denied;
    try StatusPolicy.check(a, b, contributor); catch (AccessDeniedException) denied = true;
    assert(denied);

    Defect d1, d2;
    d1.status = DefectStatus.closed;
    d2.status = DefectStatus.inProgress;
    bool conflict;
    try StatusPolicy.check(d1, d2, contributor); catch (ConflictException) conflict = true;
    assert(conflict);
}
