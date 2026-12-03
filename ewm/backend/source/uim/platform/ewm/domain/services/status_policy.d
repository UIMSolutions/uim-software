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

/// Documents that cannot be changed once they reached a terminal state.
enum isSealable(T) = is(T == WarehouseTask) || is(T == PhysicalInventory);

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Deliveries, warehouse tasks and physical inventory documents follow explicit state machines;
/// all other objects may move freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// planned → arrived → unloading → received → putawayCompleted; cancel before the goods receipt.
    static bool allowed(InboundStatus from, InboundStatus to) pure {
        if (from == to) return true;
        with (InboundStatus) final switch (from) {
        case planned:          return [arrived, cancelled].canFind(to);
        case arrived:          return [unloading, planned, cancelled].canFind(to);
        case unloading:        return [received, arrived].canFind(to);
        case received:         return [putawayCompleted].canFind(to);
        case putawayCompleted: return false;
        case cancelled:        return false;
        }
    }

    /// created → picking → picked → (packed →) loaded → goodsIssued; cancel before loading.
    static bool allowed(OutboundStatus from, OutboundStatus to) pure {
        if (from == to) return true;
        with (OutboundStatus) final switch (from) {
        case created:     return [picking, cancelled].canFind(to);
        case picking:     return [picked, created, cancelled].canFind(to);
        case picked:      return [packed, loaded, picking, cancelled].canFind(to);
        case packed:      return [loaded, picked].canFind(to);
        case loaded:      return [goodsIssued, packed].canFind(to);
        case goodsIssued: return false;
        case cancelled:   return false;
        }
    }

    /// open → inProcess → confirmed; open tasks may be confirmed directly (paper / RF one-step).
    static bool allowed(TaskStatus from, TaskStatus to) pure {
        if (from == to) return true;
        with (TaskStatus) final switch (from) {
        case open:      return [inProcess, confirmed, cancelled].canFind(to);
        case inProcess: return [confirmed, open, cancelled].canFind(to);
        case confirmed: return false;
        case cancelled: return false;
        }
    }

    /// planned → counted → posted; a counted document may be sent back for a recount.
    static bool allowed(CountStatus from, CountStatus to) pure {
        if (from == to) return true;
        with (CountStatus) final switch (from) {
        case planned:   return [counted, cancelled].canFind(to);
        case counted:   return [posted, planned, cancelled].canFind(to);
        case posted:    return false;
        case cancelled: return false;
        }
    }

    /// Terminal states of the free-form lifecycles.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == WarehouseStatus))
            return status == E.closed;
        else static if (is(E == ProductStatus))
            return status == E.discontinued;
        else static if (is(E == HandlingUnitStatus))
            return status == E.shipped;
        else static if (is(E == InboundStatus))
            return status == E.putawayCompleted || status == E.cancelled;
        else static if (is(E == OutboundStatus))
            return status == E.goodsIssued || status == E.cancelled;
        else static if (is(E == TaskStatus))
            return status == E.confirmed || status == E.cancelled;
        else static if (is(E == CountStatus))
            return status == E.posted || status == E.cancelled;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (supervisor postings).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == OutboundStatus))
            return status == E.goodsIssued;
        else static if (is(E == CountStatus))
            return status == E.posted;
        else
            return false;
    }

    /// Checks a status change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        // Completed documents are sealed: confirmed / cancelled tasks, posted / cancelled counts.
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

    /// Checks the initial status of a newly created entity: supervisor postings cannot be skipped.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(InboundStatus.planned, InboundStatus.arrived));
    assert(!StatusPolicy.allowed(InboundStatus.planned, InboundStatus.received));      // no skipping
    assert(!StatusPolicy.allowed(InboundStatus.received, InboundStatus.cancelled));    // GR posted
    assert(StatusPolicy.allowed(OutboundStatus.picked, OutboundStatus.loaded));        // loose goods
    assert(!StatusPolicy.allowed(OutboundStatus.created, OutboundStatus.goodsIssued));
    assert(!StatusPolicy.allowed(OutboundStatus.loaded, OutboundStatus.cancelled));
    assert(StatusPolicy.allowed(TaskStatus.open, TaskStatus.confirmed));
    assert(!StatusPolicy.allowed(TaskStatus.confirmed, TaskStatus.open));
    assert(StatusPolicy.allowed(CountStatus.counted, CountStatus.planned));             // recount
    assert(StatusPolicy.isTerminal(HandlingUnitStatus.shipped));
    assert(!StatusPolicy.isTerminal(BinStatus.blocked));
    assert(StatusPolicy.needsApproval(OutboundStatus.goodsIssued));
    assert(StatusPolicy.needsApproval(CountStatus.posted));

    Principal clerk;
    clerk.userId = "u1";
    clerk.scopes = [Scope.Display, Scope.Edit];
    OutboundDelivery a, b;
    a.status = OutboundStatus.loaded;
    b.status = OutboundStatus.goodsIssued;
    bool denied;
    try StatusPolicy.check(a, b, clerk); catch (AccessDeniedException) denied = true;
    assert(denied);

    WarehouseTask t1, t2;
    t1.id = "WT-1";
    t1.status = TaskStatus.confirmed;
    t2 = t1;
    StatusPolicy.check(t1, t2, clerk);              // unchanged re-save
    t2.quantity = 5;
    bool sealed;
    try StatusPolicy.check(t1, t2, clerk); catch (ConflictException) sealed = true;
    assert(sealed);

    Warehouse w1, w2;
    w1.status = WarehouseStatus.closed;
    w2.status = WarehouseStatus.active;
    bool conflict;
    try StatusPolicy.check(w1, w2, clerk); catch (ConflictException) conflict = true;
    assert(conflict);
}
