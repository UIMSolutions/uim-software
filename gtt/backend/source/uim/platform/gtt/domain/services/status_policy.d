/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.gtt.domain.entities;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.exceptions;
import uim.platform.gtt.domain.types;

@safe:

/// Objects that are frozen once they reached a terminal state (completed shipments, cancelled orders, ...).
enum isSealable(T) = is(T == Shipment) || is(T == Delivery) || is(T == PurchaseOrder) || is(T == SalesOrder)
    || is(T == TrackedProcess) || is(T == TrackingEvent);

/// Evidence: what an event reports never changes; only its name, description and sensor data may be corrected.
enum isPosting(T) = is(T == TrackingEvent);

/// Scope needed to create and change objects of an entity set (Edit unless the entity names another).
template editScopeOf(T) {
    static if (__traits(hasMember, T, "editScope"))
        enum Scope editScopeOf = T.editScope;
    else
        enum Scope editScopeOf = Scope.Edit;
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
    static bool allowed(ShipmentStatus from, ShipmentStatus to) pure {
        if (from == to) return true;
        with (ShipmentStatus) final switch (from) {
        case created:   return [inTransit, delivered, delayed, exception, cancelled].canFind(to);
        case inTransit: return [delivered, delayed, exception].canFind(to);
        case delayed:   return [inTransit, delivered, exception, cancelled].canFind(to);
        case exception: return [inTransit, delayed, delivered, cancelled].canFind(to);
        case delivered: return [completed, exception].canFind(to);
        case completed, cancelled: return false;
        }
    }

    static bool allowed(DeliveryStatus from, DeliveryStatus to) pure {
        if (from == to) return true;
        with (DeliveryStatus) final switch (from) {
        case created:    return [dispatched, inTransit, received, confirmed, exception, cancelled].canFind(to);
        case dispatched: return [inTransit, received, confirmed, exception, cancelled].canFind(to);
        case inTransit:  return [received, confirmed, exception].canFind(to);
        case received:   return [confirmed, exception].canFind(to);
        case exception:  return [dispatched, inTransit, received, confirmed, cancelled].canFind(to);
        case confirmed, cancelled: return false;
        }
    }

    static bool allowed(PurchaseOrderStatus from, PurchaseOrderStatus to) pure {
        if (from == to) return true;
        with (PurchaseOrderStatus) final switch (from) {
        case created:   return [confirmed, shipped, received, exception, cancelled].canFind(to);
        case confirmed: return [shipped, received, exception, cancelled].canFind(to);
        case shipped:   return [received, exception].canFind(to);
        case received:  return [invoiced, exception].canFind(to);
        case exception: return [confirmed, shipped, received, cancelled].canFind(to);
        case invoiced, cancelled: return false;
        }
    }

    static bool allowed(SalesOrderStatus from, SalesOrderStatus to) pure {
        if (from == to) return true;
        with (SalesOrderStatus) final switch (from) {
        case accepted:  return [picking, packing, shipped, delivered, exception, cancelled].canFind(to);
        case picking:   return [packing, shipped, delivered, exception, cancelled].canFind(to);
        case packing:   return [picking, shipped, delivered, exception, cancelled].canFind(to);
        case shipped:   return [delivered, exception].canFind(to);
        case exception: return [picking, packing, shipped, delivered, cancelled].canFind(to);
        case delivered, cancelled: return false;
        }
    }

    static bool allowed(ProcessStatus from, ProcessStatus to) pure {
        if (from == to) return true;
        with (ProcessStatus) final switch (from) {
        case initiated:  return [inProgress, exception, cancelled].canFind(to);
        case inProgress: return [completed, exception, cancelled].canFind(to);
        case exception:  return [inProgress, completed, cancelled].canFind(to);
        case completed, cancelled: return false;
        }
    }

    static bool allowed(ModelStatus from, ModelStatus to) pure {
        if (from == to) return true;
        with (ModelStatus) final switch (from) {
        case draft:       return [active, deprecated_].canFind(to);
        case active:      return to == deprecated_;
        case deprecated_: return to == active;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ShipmentStatus))
            return status == E.completed || status == E.cancelled;
        else static if (is(E == DeliveryStatus))
            return status == E.confirmed || status == E.cancelled;
        else static if (is(E == PurchaseOrderStatus))
            return status == E.invoiced || status == E.cancelled;
        else static if (is(E == SalesOrderStatus))
            return status == E.delivered || status == E.cancelled;
        else static if (is(E == ProcessStatus))
            return status == E.completed || status == E.cancelled;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (control tower decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ModelStatus))
            return status == E.active;
        else static if (__traits(hasMember, E, "cancelled"))
            return status == E.cancelled;
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        // Terminal objects are sealed; evidence may only change its status.
        static if (isSealable!T) {
            if (before.id.length && (isTerminal(before.status) || isPosting!T)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                static if (isPosting!T) {
                    a.name = b.name;
                    a.description = b.description;
                    a.sensorData = b.sensorData;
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

    /// Checks the initial status of a newly created entity: control tower decisions cannot be skipped, and objects with a
    /// state machine cannot start in a terminal state.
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
    assert(StatusPolicy.allowed(ShipmentStatus.created, ShipmentStatus.inTransit));
    assert(!StatusPolicy.allowed(ShipmentStatus.completed, ShipmentStatus.inTransit));
    assert(StatusPolicy.allowed(DeliveryStatus.exception, DeliveryStatus.received));
    assert(!StatusPolicy.allowed(PurchaseOrderStatus.created, PurchaseOrderStatus.invoiced));
    assert(!StatusPolicy.allowed(SalesOrderStatus.delivered, SalesOrderStatus.picking));
    assert(StatusPolicy.needsApproval(ModelStatus.active) && StatusPolicy.needsApproval(ShipmentStatus.cancelled));
    assert(!StatusPolicy.needsApproval(ShipmentStatus.delivered));
    static assert(editScopeOf!TrackingModel == Scope.Model && editScopeOf!Shipment == Scope.Edit);
    static assert(editScopeOf!TrackingEvent == Scope.Report && deleteScopeOf!TrackingEvent == Scope.Edit);

    Principal designer;
    designer.userId = "u1";
    designer.scopes = [Scope.Display, Scope.Edit, Scope.Model];
    TrackingModel a, b;
    b.status = ModelStatus.active;
    bool denied;
    try StatusPolicy.check(a, b, designer); catch (AccessDeniedException) denied = true;
    assert(denied);
    Principal manager = designer;
    manager.scopes ~= Scope.Approve;
    StatusPolicy.check(a, b, manager);

    // Events are evidence: what they report cannot be changed.
    TrackingEvent e1, e2;
    e1.id = "EVT-1";
    e1.eventType = EventType.departure;
    e2 = e1;
    e2.description = "Gate 4";
    StatusPolicy.check(e1, e2, designer);
    e2.eventType = EventType.arrival;
    bool sealed;
    try StatusPolicy.check(e1, e2, manager); catch (ConflictException) sealed = true;
    assert(sealed);

    // Finished documents are sealed, an unchanged re-save is fine.
    Shipment c1, c2;
    c1.id = "SHP-1";
    c1.status = ShipmentStatus.completed;
    c2 = c1;
    StatusPolicy.check(c1, c2, designer);
    c2.name = "changed";
    sealed = false;
    try StatusPolicy.check(c1, c2, manager); catch (ConflictException) sealed = true;
    assert(sealed);

    // New objects cannot skip approvals or start in a terminal status.
    Shipment done;
    done.status = ShipmentStatus.cancelled;
    bool rejected;
    try StatusPolicy.checkInitial(done, designer); catch (AccessDeniedException) rejected = true;
    assert(rejected);
    rejected = false;
    try StatusPolicy.checkInitial(done, manager); catch (ConflictException) rejected = true;
    assert(rejected);
}
