/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.eam.domain.entities;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.exceptions;
import uim.platform.eam.domain.types;

@safe:

/// Documents that are frozen once they reached a terminal state (closed / cancelled orders, cancelled
/// notifications, completed plans).
enum isSealable(T) = is(T == MaintenanceOrder) || is(T == MaintenanceNotification) || is(T == MaintenancePlan);

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Orders and notifications follow explicit state machines; technical objects, work centers, spare parts and
/// plans move freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// created → released → inProgress → completed (technically complete) → closed; cancel before work starts;
    /// a released order can be sent back to planning, a technically completed order can be reopened.
    static bool allowed(OrderStatus from, OrderStatus to) pure {
        if (from == to) return true;
        with (OrderStatus) final switch (from) {
        case created:    return [released, cancelled].canFind(to);
        case released:   return [inProgress, completed, created, cancelled].canFind(to);
        case inProgress: return [completed].canFind(to);
        case completed:  return [inProgress, closed].canFind(to);
        case closed:     return false;
        case cancelled:  return false;
        }
    }

    /// outstanding → inProcess → completed; postponed in between; completed notifications can be reopened.
    static bool allowed(NotificationStatus from, NotificationStatus to) pure {
        if (from == to) return true;
        with (NotificationStatus) final switch (from) {
        case outstanding: return [inProcess, postponed, completed, cancelled].canFind(to);
        case inProcess:   return [completed, postponed, outstanding].canFind(to);
        case postponed:   return [outstanding, inProcess, cancelled].canFind(to);
        case completed:   return [inProcess, outstanding].canFind(to);
        case cancelled:   return false;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == EquipmentStatus))
            return status == E.decommissioned;
        else static if (is(E == FunctionalLocationStatus))
            return status == E.decommissioned;
        else static if (is(E == OrderStatus))
            return status == E.closed || status == E.cancelled;
        else static if (is(E == NotificationStatus))
            return status == E.cancelled;
        else static if (is(E == PlanStatus))
            return status == E.completed;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (maintenance decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == OrderStatus))
            return status == E.released || status == E.closed;
        else static if (is(E == EquipmentStatus))
            return status == E.decommissioned;
        else static if (is(E == FunctionalLocationStatus))
            return status == E.decommissioned;
        else static if (is(E == PlanStatus))
            return status == E.completed;
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        // Terminal documents are sealed: only an unchanged re-save is accepted.
        static if (isSealable!T) {
            if (before.id.length && isTerminal(before.status)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                if (a != b)
                    throw new ConflictException("error.immutable", [T.entitySet, before.id, before.status.to!string]);
                return;
            }
        }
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

    /// Checks the initial status of a newly created entity: supervisor decisions cannot be skipped,
    /// and objects with a state machine start in their first state.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
            if (isTerminal(value.status) && value.status != E.init)
                throw new ConflictException("error.transition", [E.init.to!string, value.status.to!string]);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(OrderStatus.created, OrderStatus.released));
    assert(!StatusPolicy.allowed(OrderStatus.created, OrderStatus.inProgress));        // release first
    assert(!StatusPolicy.allowed(OrderStatus.inProgress, OrderStatus.cancelled));      // work has started
    assert(StatusPolicy.allowed(OrderStatus.completed, OrderStatus.inProgress));       // reopen
    assert(!StatusPolicy.allowed(OrderStatus.closed, OrderStatus.completed));
    assert(StatusPolicy.allowed(NotificationStatus.completed, NotificationStatus.inProcess));
    assert(!StatusPolicy.allowed(NotificationStatus.cancelled, NotificationStatus.outstanding));
    assert(StatusPolicy.isTerminal(EquipmentStatus.decommissioned) && !StatusPolicy.isTerminal(EquipmentStatus.inactive));
    assert(StatusPolicy.needsApproval(OrderStatus.released) && StatusPolicy.needsApproval(OrderStatus.closed));
    assert(!StatusPolicy.needsApproval(OrderStatus.completed));

    Principal planner;
    planner.userId = "u1";
    planner.scopes = [Scope.Display, Scope.Edit];
    MaintenanceOrder a, b;
    a.status = OrderStatus.created;
    b.status = OrderStatus.released;
    bool denied;
    try StatusPolicy.check(a, b, planner); catch (AccessDeniedException) denied = true;
    assert(denied);
    Principal supervisor = planner;
    supervisor.scopes ~= Scope.Approve;
    StatusPolicy.check(a, b, supervisor);

    // Technicians complete released work without approval.
    a.status = OrderStatus.inProgress;
    b.status = OrderStatus.completed;
    StatusPolicy.check(a, b, planner);

    // Closed orders are sealed, an unchanged re-save is fine.
    MaintenanceOrder c1, c2;
    c1.id = "MO-1";
    c1.status = OrderStatus.closed;
    c2 = c1;
    StatusPolicy.check(c1, c2, planner);
    c2.notes = "changed";
    bool sealed;
    try StatusPolicy.check(c1, c2, planner); catch (ConflictException) sealed = true;
    assert(sealed);

    // Decommissioning is a supervisor decision and final.
    Equipment e1, e2;
    e2.status = EquipmentStatus.decommissioned;
    denied = false;
    try StatusPolicy.check(e1, e2, planner); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(e1, e2, supervisor);
    bool conflict;
    try StatusPolicy.check(e2, e1, supervisor); catch (ConflictException) conflict = true;
    assert(conflict);

    // New documents cannot be created in a terminal state.
    MaintenanceNotification done;
    done.status = NotificationStatus.cancelled;
    conflict = false;
    try StatusPolicy.checkInitial(done, supervisor); catch (ConflictException) conflict = true;
    assert(conflict);
}
