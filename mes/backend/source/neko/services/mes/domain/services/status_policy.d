/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import neko.services.mes.domain.entities;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.exceptions;
import neko.services.mes.domain.types;

@safe:

/// Objects that are frozen once they reached a terminal state (closed orders, completed operations,
/// decided inspections, closed nonconformances and downtimes, reversed postings).
enum isSealable(T) = is(T == ProductionOrder) || is(T == Operation) || is(T == ProductionConfirmation)
    || is(T == MaterialConsumption) || is(T == QualityInspection) || is(T == Nonconformance) || is(T == DowntimeEvent);

/// Posting documents: once posted, only the reversal (status and reason) may change.
enum isPosting(T) = is(T == ProductionConfirmation) || is(T == MaterialConsumption);

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Orders, operations, inspections, nonconformances, postings and downtimes follow explicit state machines;
/// work centers, materials and batches move freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// created → released → inProcess → completed → closed; hold and resume; cancel before production starts.
    static bool allowed(OrderStatus from, OrderStatus to) pure {
        if (from == to) return true;
        with (OrderStatus) final switch (from) {
        case created:   return [released, cancelled].canFind(to);
        case released:  return [inProcess, onHold, created, cancelled].canFind(to);
        case inProcess: return [onHold, completed].canFind(to);
        case onHold:    return [released, inProcess, cancelled].canFind(to);
        case completed: return [closed].canFind(to);
        case closed:    return false;
        case cancelled: return false;
        }
    }

    /// queued → active ⇄ onHold → completed; cancel while nothing is produced.
    static bool allowed(OperationStatus from, OperationStatus to) pure {
        if (from == to) return true;
        with (OperationStatus) final switch (from) {
        case queued:    return [active, cancelled].canFind(to);
        case active:    return [onHold, completed].canFind(to);
        case onHold:    return [active, cancelled].canFind(to);
        case completed: return false;
        case cancelled: return false;
        }
    }

    /// planned → inInspection → recorded → accepted / rejected; a recorded result can be measured again.
    static bool allowed(InspectionStatus from, InspectionStatus to) pure {
        if (from == to) return true;
        with (InspectionStatus) final switch (from) {
        case planned:      return [inInspection, recorded, cancelled].canFind(to);
        case inInspection: return [recorded, planned, cancelled].canFind(to);
        case recorded:     return [accepted, rejected, inInspection].canFind(to);
        case accepted:     return false;
        case rejected:     return false;
        case cancelled:    return false;
        }
    }

    /// open → underReview → dispositioned → closed; the disposition can be sent back for review.
    static bool allowed(NonconformanceStatus from, NonconformanceStatus to) pure {
        if (from == to) return true;
        with (NonconformanceStatus) final switch (from) {
        case open:          return [underReview, dispositioned, cancelled].canFind(to);
        case underReview:   return [dispositioned, open, cancelled].canFind(to);
        case dispositioned: return [closed, underReview].canFind(to);
        case closed:        return false;
        case cancelled:     return false;
        }
    }

    static bool allowed(ConfirmationStatus from, ConfirmationStatus to) pure {
        return from == to || (from == ConfirmationStatus.posted && to == ConfirmationStatus.reversed);
    }

    static bool allowed(ConsumptionStatus from, ConsumptionStatus to) pure {
        return from == to || (from == ConsumptionStatus.posted && to == ConsumptionStatus.reversed);
    }

    static bool allowed(DowntimeStatus from, DowntimeStatus to) pure {
        return from == to || (from == DowntimeStatus.open && to == DowntimeStatus.closed);
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == WorkCenterStatus))
            return status == E.retired;
        else static if (is(E == MaterialStatus))
            return status == E.discontinued;
        else static if (is(E == BatchStatus))
            return status == E.consumed;
        else static if (is(E == OrderStatus))
            return status == E.closed || status == E.cancelled;
        else static if (is(E == OperationStatus))
            return status == E.completed || status == E.cancelled;
        else static if (is(E == ConfirmationStatus))
            return status == E.reversed;
        else static if (is(E == ConsumptionStatus))
            return status == E.reversed;
        else static if (is(E == InspectionStatus))
            return status == E.accepted || status == E.rejected || status == E.cancelled;
        else static if (is(E == NonconformanceStatus))
            return status == E.closed || status == E.cancelled;
        else static if (is(E == DowntimeStatus))
            return status == E.closed;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (supervisor decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == OrderStatus))
            return status == E.released || status == E.closed;
        else static if (is(E == InspectionStatus))
            return status == E.accepted || status == E.rejected;
        else static if (is(E == BatchStatus))
            return status == E.released;
        else static if (is(E == NonconformanceStatus))
            return status == E.dispositioned;
        else static if (is(E == ConfirmationStatus))
            return status == E.reversed;
        else static if (is(E == ConsumptionStatus))
            return status == E.reversed;
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        // Terminal objects are sealed; posted documents may only be reversed.
        static if (isSealable!T) {
            if (before.id.length && (isTerminal(before.status) || isPosting!T)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                static if (isPosting!T) {
                    if (!isTerminal(before.status)) {
                        a.status = b.status;
                        a.reversalReason = b.reversalReason;
                    }
                }
                if (a != b)
                    throw new ConflictException("error.immutable", [T.entitySet, before.id, before.status.to!string]);
                if (isTerminal(before.status))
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
            static if (__traits(compiles, allowed(E.init, E.init))) {
                if (isTerminal(value.status) && value.status != E.init)
                    throw new ConflictException("error.transition", [E.init.to!string, value.status.to!string]);
            }
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(OrderStatus.created, OrderStatus.released));
    assert(!StatusPolicy.allowed(OrderStatus.created, OrderStatus.completed));        // no skipping
    assert(!StatusPolicy.allowed(OrderStatus.inProcess, OrderStatus.cancelled));      // production started
    assert(StatusPolicy.allowed(OrderStatus.onHold, OrderStatus.inProcess));          // resume
    assert(StatusPolicy.allowed(OperationStatus.active, OperationStatus.completed));
    assert(!StatusPolicy.allowed(OperationStatus.completed, OperationStatus.active));
    assert(StatusPolicy.allowed(InspectionStatus.recorded, InspectionStatus.inInspection));
    assert(!StatusPolicy.allowed(ConfirmationStatus.reversed, ConfirmationStatus.posted));
    assert(StatusPolicy.isTerminal(BatchStatus.consumed));
    assert(!StatusPolicy.isTerminal(BatchStatus.blocked));
    assert(StatusPolicy.needsApproval(OrderStatus.released));
    assert(StatusPolicy.needsApproval(InspectionStatus.rejected));
    assert(StatusPolicy.needsApproval(BatchStatus.released));

    Principal operator;
    operator.userId = "u1";
    operator.scopes = [Scope.Display, Scope.Edit];
    ProductionOrder a, b;
    a.status = OrderStatus.created;
    b.status = OrderStatus.released;
    bool denied;
    try StatusPolicy.check(a, b, operator); catch (AccessDeniedException) denied = true;
    assert(denied);

    // A posted confirmation can only be reversed.
    ProductionConfirmation c1, c2;
    c1.id = "CNF-1";
    c1.yieldQuantity = 10;
    c2 = c1;
    c2.yieldQuantity = 12;
    bool sealed;
    try StatusPolicy.check(c1, c2, operator); catch (ConflictException) sealed = true;
    assert(sealed);
    c2 = c1;
    c2.status = ConfirmationStatus.reversed;
    c2.reversalReason = "wrong operation";
    denied = false;
    try StatusPolicy.check(c1, c2, operator); catch (AccessDeniedException) denied = true;
    assert(denied);                                    // reversal needs Approve
    Principal supervisor = operator;
    supervisor.scopes ~= Scope.Approve;
    StatusPolicy.check(c1, c2, supervisor);

    // Completed operations are sealed, an unchanged re-save is fine.
    Operation o1, o2;
    o1.id = "OP-1";
    o1.status = OperationStatus.completed;
    o2 = o1;
    StatusPolicy.check(o1, o2, operator);
    o2.name = "renamed";
    sealed = false;
    try StatusPolicy.check(o1, o2, operator); catch (ConflictException) sealed = true;
    assert(sealed);

    WorkCenter w1, w2;
    w1.status = WorkCenterStatus.retired;
    w2.status = WorkCenterStatus.active;
    bool conflict;
    try StatusPolicy.check(w1, w2, operator); catch (ConflictException) conflict = true;
    assert(conflict);

    // New objects cannot be created in a terminal state.
    Operation done;
    done.status = OperationStatus.completed;
    conflict = false;
    try StatusPolicy.checkInitial(done, supervisor); catch (ConflictException) conflict = true;
    assert(conflict);
}
