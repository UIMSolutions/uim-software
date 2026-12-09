/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.siem.domain.entities;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.exceptions;
import uim.platform.siem.domain.types;

@safe:

/// Documents that are frozen once they reached a terminal state (closed / cancelled requisitions and orders,
/// reversed goods receipts).
enum isSealable(T) = is(T == PurchaseRequisition) || is(T == PurchaseOrder) || is(T == GoodsReceipt);

/// Posting documents: once posted, only the reversal (status and reason) may change.
enum isPosting(T) = is(T == GoodsReceipt);

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Requisitions, purchase orders and goods receipts follow explicit state machines; plants, storage locations,
/// materials, vendors and info records move freely between their states until they reach a terminal state.
struct StatusPolicy {
    /// open → released → converted → closed; a released requisition can be sent back; cancel before conversion.
    static bool allowed(RequisitionStatus from, RequisitionStatus to) pure {
        if (from == to) return true;
        with (RequisitionStatus) final switch (from) {
        case open:      return [released, cancelled].canFind(to);
        case released:  return [converted, open, cancelled].canFind(to);
        case converted: return [closed].canFind(to);
        case closed:    return false;
        case cancelled: return false;
        }
    }

    /// created → released → partiallyReceived → received → closed; cancel before the first receipt.
    /// The receipt states are normally set by the goods receipt postings.
    static bool allowed(PurchaseOrderStatus from, PurchaseOrderStatus to) pure {
        if (from == to) return true;
        with (PurchaseOrderStatus) final switch (from) {
        case created:           return [released, cancelled].canFind(to);
        case released:          return [partiallyReceived, received, created, cancelled].canFind(to);
        case partiallyReceived: return [received, closed].canFind(to);
        case received:          return [partiallyReceived, closed].canFind(to);
        case closed:            return false;
        case cancelled:         return false;
        }
    }

    static bool allowed(GoodsReceiptStatus from, GoodsReceiptStatus to) pure {
        return from == to || (from == GoodsReceiptStatus.posted && to == GoodsReceiptStatus.reversed);
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == MaterialStatus))
            return status == E.discontinued;
        else static if (is(E == VendorStatus))
            return status == E.archived;
        else static if (is(E == RequisitionStatus))
            return status == E.closed || status == E.cancelled;
        else static if (is(E == PurchaseOrderStatus))
            return status == E.closed || status == E.cancelled;
        else static if (is(E == GoodsReceiptStatus))
            return status == E.reversed;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (purchasing decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == RequisitionStatus))
            return status == E.released;
        else static if (is(E == PurchaseOrderStatus))
            return status == E.released || status == E.closed;
        else static if (is(E == GoodsReceiptStatus))
            return status == E.reversed;
        else static if (is(E == VendorStatus))
            return status == E.blocked || status == E.archived;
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
    assert(StatusPolicy.allowed(RequisitionStatus.open, RequisitionStatus.released));
    assert(!StatusPolicy.allowed(RequisitionStatus.open, RequisitionStatus.converted));       // release first
    assert(StatusPolicy.allowed(PurchaseOrderStatus.created, PurchaseOrderStatus.released));
    assert(!StatusPolicy.allowed(PurchaseOrderStatus.partiallyReceived, PurchaseOrderStatus.cancelled));
    assert(!StatusPolicy.allowed(PurchaseOrderStatus.created, PurchaseOrderStatus.received));
    assert(!StatusPolicy.allowed(GoodsReceiptStatus.reversed, GoodsReceiptStatus.posted));
    assert(StatusPolicy.isTerminal(VendorStatus.archived) && !StatusPolicy.isTerminal(VendorStatus.blocked));
    assert(StatusPolicy.needsApproval(PurchaseOrderStatus.released) && StatusPolicy.needsApproval(PurchaseOrderStatus.closed));
    assert(!StatusPolicy.needsApproval(PurchaseOrderStatus.partiallyReceived));

    Principal buyer;
    buyer.userId = "u1";
    buyer.scopes = [Scope.Display, Scope.Edit];
    PurchaseOrder a, b;
    a.status = PurchaseOrderStatus.created;
    b.status = PurchaseOrderStatus.released;
    bool denied;
    try StatusPolicy.check(a, b, buyer); catch (AccessDeniedException) denied = true;
    assert(denied);
    Principal manager = buyer;
    manager.scopes ~= Scope.Approve;
    StatusPolicy.check(a, b, manager);

    // A posted goods receipt can only be reversed, and only by a manager.
    GoodsReceipt r1, r2;
    r1.id = "GR-1";
    r1.quantity = 10;
    r2 = r1;
    r2.quantity = 12;
    bool sealed;
    try StatusPolicy.check(r1, r2, buyer); catch (ConflictException) sealed = true;
    assert(sealed);
    r2 = r1;
    r2.status = GoodsReceiptStatus.reversed;
    r2.reversalReason = "wrong order";
    denied = false;
    try StatusPolicy.check(r1, r2, buyer); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(r1, r2, manager);

    // Closed orders are sealed, an unchanged re-save is fine.
    PurchaseOrder c1, c2;
    c1.id = "PO-1";
    c1.status = PurchaseOrderStatus.closed;
    c2 = c1;
    StatusPolicy.check(c1, c2, buyer);
    c2.notes = "changed";
    sealed = false;
    try StatusPolicy.check(c1, c2, buyer); catch (ConflictException) sealed = true;
    assert(sealed);

    Material m1, m2;
    m1.status = MaterialStatus.discontinued;
    m2.status = MaterialStatus.active;
    bool conflict;
    try StatusPolicy.check(m1, m2, manager); catch (ConflictException) conflict = true;
    assert(conflict);

    // New documents cannot be created in a terminal state.
    PurchaseRequisition done;
    done.status = RequisitionStatus.closed;
    conflict = false;
    try StatusPolicy.checkInitial(done, manager); catch (ConflictException) conflict = true;
    assert(conflict);
}
