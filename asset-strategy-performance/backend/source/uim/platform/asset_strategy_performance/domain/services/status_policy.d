/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.asset_strategy_performance.domain.entities;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.exceptions;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Objects that are frozen once they reached a terminal state (obsolete objects, closed changes, ...).
enum isSealable(T) = __traits(hasMember, T, "status");

/// Versioned objects that are locked while released: only their status may change (revise, obsolete).
enum isLockedWhenReleased(T) = is(typeof(T.status) == ReleaseStatus);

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
    static bool allowed(ProductStatus from, ProductStatus to) pure {
        if (from == to) return true;
        with (ProductStatus) final switch (from) {
        case inDesign: return [inReview, obsolete].canFind(to);
        case inReview: return [inDesign, released, obsolete].canFind(to);
        case released: return [inReview, phaseOut, blocked].canFind(to);
        case phaseOut: return [released, blocked, obsolete].canFind(to);
        case blocked:  return [released, phaseOut, obsolete].canFind(to);
        case obsolete: return false;
        }
    }

    static bool allowed(ReleaseStatus from, ReleaseStatus to) pure {
        if (from == to) return true;
        with (ReleaseStatus) final switch (from) {
        case draft:    return [inReview, obsolete].canFind(to);
        case inReview: return [draft, released, obsolete].canFind(to);
        case released: return [inReview, obsolete].canFind(to);
        case obsolete: return false;
        }
    }

    static bool allowed(ChangeStatus from, ChangeStatus to) pure {
        if (from == to) return true;
        with (ChangeStatus) final switch (from) {
        case draft:       return [submitted, cancelled].canFind(to);
        case submitted:   return [draft, inReview, approved, rejected, cancelled].canFind(to);
        case inReview:    return [submitted, approved, rejected].canFind(to);
        case approved:    return [implemented, cancelled].canFind(to);
        case rejected:    return [draft, closed].canFind(to);
        case implemented: return to == closed;
        case closed, cancelled: return false;
        }
    }

    static bool allowed(CollaborationStatus from, CollaborationStatus to) pure {
        if (from == to) return true;
        with (CollaborationStatus) final switch (from) {
        case open:       return [inProgress, resolved, cancelled].canFind(to);
        case inProgress: return [open, resolved, cancelled].canFind(to);
        case resolved:   return [inProgress, closed].canFind(to);
        case closed, cancelled: return false;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ProductStatus) || is(E == ReleaseStatus))
            return status == E.obsolete;
        else static if (is(E == ChangeStatus) || is(E == CollaborationStatus))
            return status == E.closed || status == E.cancelled;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (change board decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ProductStatus))
            return status == E.released || status == E.obsolete || status == E.blocked;
        else static if (is(E == ReleaseStatus))
            return status == E.released || status == E.obsolete;
        else static if (is(E == ChangeStatus))
            return status == E.approved || status == E.rejected;
        else
            return false;
    }

    /// Status values that need the Edit scope although the object is editable with Collaborate: implementing and
    /// closing a change request is engineering work (implementation releases the affected objects).
    static bool needsEdit(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ChangeStatus))
            return status == E.implemented || status == E.closed;
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            // Terminal objects are sealed; released versioned objects only change their status.
            static if (isLockedWhenReleased!T)
                immutable locked = before.status == ReleaseStatus.released;
            else
                enum locked = false;
            if (before.id.length && (isTerminal(before.status) || locked)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                a.status = b.status;
                if (a != b)
                    throw new ConflictException(isTerminal(before.status) ? "error.immutable" : "error.released",
                        [T.entitySet, before.id, before.status.to!string]);
                if (isTerminal(before.status) && before.status != after.status)
                    throw new ConflictException("error.transition", [before.status.to!string, after.status.to!string]);
            }
            if (before.status == after.status)
                return;
            if (!allowed(before.status, after.status))
                throw new ConflictException("error.transition", [before.status.to!string, after.status.to!string]);
            if (needsApproval(after.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
            if (needsEdit(after.status) && !actor.has(Scope.Edit))
                throw new AccessDeniedException(Scope.Edit.to!string);
            // Cancelling an approved change undoes a decision.
            static if (is(E == ChangeStatus))
                if (before.status == E.approved && after.status == E.cancelled && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
            // A revision of a released object is a change board decision (approved change requests revise
            // their objects as system postings).
            static if (is(E == ReleaseStatus) || is(E == ProductStatus))
                if (before.status == E.released && after.status == E.inReview && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
        }
    }

    /// Checks the initial status of a newly created entity: decisions cannot be skipped, and objects cannot start
    /// in a terminal state.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
            if (needsEdit(value.status) && !actor.has(Scope.Edit))
                throw new AccessDeniedException(Scope.Edit.to!string);
            if (isTerminal(value.status) && value.status != E.init)
                throw new ConflictException("error.transition", [E.init.to!string, value.status.to!string]);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(ProductStatus.inDesign, ProductStatus.inReview));
    assert(!StatusPolicy.allowed(ProductStatus.inDesign, ProductStatus.released));
    assert(!StatusPolicy.allowed(ProductStatus.obsolete, ProductStatus.released));
    assert(StatusPolicy.allowed(ReleaseStatus.released, ReleaseStatus.inReview));
    assert(!StatusPolicy.allowed(ChangeStatus.draft, ChangeStatus.approved));
    assert(StatusPolicy.allowed(ChangeStatus.rejected, ChangeStatus.draft));
    assert(!StatusPolicy.allowed(CollaborationStatus.closed, CollaborationStatus.open));
    assert(StatusPolicy.needsApproval(ReleaseStatus.released) && StatusPolicy.needsApproval(ChangeStatus.approved));
    assert(!StatusPolicy.needsApproval(ChangeStatus.cancelled) && !StatusPolicy.needsApproval(CollaborationStatus.resolved));
    assert(StatusPolicy.needsEdit(ChangeStatus.implemented) && !StatusPolicy.needsEdit(ChangeStatus.submitted));
    static assert(editScopeOf!ChangeRequest == Scope.Collaborate && editScopeOf!BillOfMaterial == Scope.Edit);
    static assert(deleteScopeOf!ChangeRequest == Scope.Edit && deleteScopeOf!Collaboration == Scope.Collaborate);

    Principal engineer;
    engineer.userId = "u1";
    engineer.scopes = [Scope.Display, Scope.Collaborate, Scope.Edit];
    Principal manager = engineer;
    manager.scopes ~= Scope.Approve;

    // Releasing is a decision.
    BillOfMaterial a, b;
    a.id = "BOM-1";
    a.status = ReleaseStatus.inReview;
    b = a;
    b.status = ReleaseStatus.released;
    bool denied;
    try StatusPolicy.check(a, b, engineer); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(a, b, manager);

    // Released objects are locked: an unchanged re-save is fine, a change is not.
    auto r1 = b, r2 = b;
    StatusPolicy.check(r1, r2, engineer);
    r2.components = "PRD-9:1";
    bool locked;
    try StatusPolicy.check(r1, r2, manager); catch (ConflictException e) locked = e.messageKey == "error.released";
    assert(locked);

    // A revision (released → inReview) needs Approve.
    r2 = r1;
    r2.status = ReleaseStatus.inReview;
    denied = false;
    try StatusPolicy.check(r1, r2, engineer); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(r1, r2, manager);

    // Closed changes are sealed.
    ChangeRequest c1, c2;
    c1.id = "ECR-1";
    c1.status = ChangeStatus.closed;
    c2 = c1;
    StatusPolicy.check(c1, c2, engineer);
    c2.name = "changed";
    bool sealed;
    try StatusPolicy.check(c1, c2, manager); catch (ConflictException) sealed = true;
    assert(sealed);

    // New objects cannot skip decisions or start in a terminal status.
    Product done;
    done.status = ProductStatus.released;
    bool rejected;
    try StatusPolicy.checkInitial(done, engineer); catch (AccessDeniedException) rejected = true;
    assert(rejected);
    StatusPolicy.checkInitial(done, manager);
    done.status = ProductStatus.obsolete;
    rejected = false;
    try StatusPolicy.checkInitial(done, manager); catch (ConflictException) rejected = true;
    assert(rejected);
}
