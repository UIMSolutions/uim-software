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

/// An approved assessment is the basis of the criticality of its equipment: its content is sealed, only archiving
/// remains (a changed assessment is a new one).
enum isLockedWhenApproved(T) = is(typeof(T.status) == AssessmentStatus);

/// The status in which the content of a lockable entity is sealed ("released" / "approved").
template lockedStatus(T) {
    static if (isLockedWhenReleased!T)
        enum lockedStatus = "released";
    else static if (isLockedWhenApproved!T)
        enum lockedStatus = "approved";
    else
        enum lockedStatus = "";
}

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
    static bool allowed(LocationStatus from, LocationStatus to) pure {
        if (from == to) return true;
        with (LocationStatus) final switch (from) {
        case underConstruction: return [active, decommissioned].canFind(to);
        case active:            return [inactive, decommissioned].canFind(to);
        case inactive:          return [active, decommissioned].canFind(to);
        case decommissioned:    return false;
        }
    }

    static bool allowed(ModelStatus from, ModelStatus to) pure {
        if (from == to) return true;
        with (ModelStatus) final switch (from) {
        case draft:     return [published, obsolete].canFind(to);
        case published: return [draft, obsolete].canFind(to);
        case obsolete:  return false;
        }
    }

    static bool allowed(EquipmentStatus from, EquipmentStatus to) pure {
        if (from == to) return true;
        with (EquipmentStatus) final switch (from) {
        case planned:        return [active, decommissioned].canFind(to);
        case active:         return [inMaintenance, standby, decommissioned].canFind(to);
        case inMaintenance:  return [active, standby, decommissioned].canFind(to);
        case standby:        return [active, inMaintenance, decommissioned].canFind(to);
        case decommissioned: return false;
        }
    }

    /// Operating conditions change freely.
    static bool allowed(FunctionStatus from, FunctionStatus to) pure {
        return true;
    }

    static bool allowed(FailureModeStatus from, FailureModeStatus to) pure {
        if (from == to) return true;
        with (FailureModeStatus) final switch (from) {
        case identified:        return [analyzed, mitigationPlanned, accepted, closed].canFind(to);
        case analyzed:          return [identified, mitigationPlanned, accepted, closed].canFind(to);
        case mitigationPlanned: return [analyzed, mitigated, accepted, closed].canFind(to);
        case mitigated:         return [mitigationPlanned, closed].canFind(to);
        case accepted:          return [analyzed, closed].canFind(to);
        case closed:            return false;
        }
    }

    static bool allowed(AssessmentStatus from, AssessmentStatus to) pure {
        if (from == to) return true;
        with (AssessmentStatus) final switch (from) {
        case draft:      return [inProgress, completed].canFind(to);
        case inProgress: return [draft, completed].canFind(to);
        case completed:  return [inProgress, approved, rejected].canFind(to);
        case approved:   return to == archived;
        case rejected:   return [inProgress, archived].canFind(to);
        case archived:   return false;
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

    /// Derived by the system from the readings.
    static bool allowed(IndicatorStatus from, IndicatorStatus to) pure {
        return true;
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == LocationStatus) || is(E == EquipmentStatus))
            return status == E.decommissioned;
        else static if (is(E == ModelStatus) || is(E == ReleaseStatus))
            return status == E.obsolete;
        else static if (is(E == FailureModeStatus))
            return status == E.closed;
        else static if (is(E == AssessmentStatus))
            return status == E.archived;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (asset management decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == LocationStatus) || is(E == EquipmentStatus))
            return status == E.decommissioned;
        else static if (is(E == ModelStatus))
            return status == E.published || status == E.obsolete;
        else static if (is(E == ReleaseStatus))
            return status == E.released || status == E.obsolete;
        else static if (is(E == FailureModeStatus))
            return status == E.accepted;
        else static if (is(E == AssessmentStatus))
            return status == E.approved || status == E.rejected;
        else
            return false;
    }

    /// Status values that need the Edit scope although the object is editable with Collaborate: closing a failure
    /// mode ends the FMEA line (engineering decision).
    static bool needsEdit(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == FailureModeStatus))
            return status == E.closed;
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
            else static if (isLockedWhenApproved!T)
                immutable locked = before.status == AssessmentStatus.approved;
            else
                enum locked = false;
            if (before.id.length && (isTerminal(before.status) || locked)) {
                T a = before, b = after;
                a.modifiedBy = b.modifiedBy;
                a.modifiedAt = b.modifiedAt;
                a.status = b.status;
                if (a != b)
                    throw new ConflictException(isTerminal(before.status) ? "error.immutable"
                        : (isLockedWhenApproved!T ? "error.approved" : "error.released"),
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
            // Leaving a decision undoes it: reopening an accepted risk, archiving the approved assessment by hand.
            static if (is(E == FailureModeStatus))
                if (before.status == E.accepted && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
            static if (is(E == AssessmentStatus))
                if (before.status == E.approved && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
            // A revision of a released instruction and the rework of a published model are decisions.
            static if (is(E == ReleaseStatus))
                if (before.status == E.released && after.status == E.inReview && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
            static if (is(E == ModelStatus))
                if (before.status == E.published && !actor.has(Scope.Approve))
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
    assert(StatusPolicy.allowed(EquipmentStatus.planned, EquipmentStatus.active));
    assert(!StatusPolicy.allowed(EquipmentStatus.planned, EquipmentStatus.standby));
    assert(!StatusPolicy.allowed(EquipmentStatus.decommissioned, EquipmentStatus.active));
    assert(StatusPolicy.allowed(ReleaseStatus.released, ReleaseStatus.inReview));
    assert(!StatusPolicy.allowed(AssessmentStatus.draft, AssessmentStatus.approved));
    assert(StatusPolicy.allowed(AssessmentStatus.rejected, AssessmentStatus.inProgress));
    assert(!StatusPolicy.allowed(FailureModeStatus.closed, FailureModeStatus.identified));
    assert(StatusPolicy.allowed(FunctionStatus.failed, FunctionStatus.operational));
    assert(StatusPolicy.needsApproval(ReleaseStatus.released) && StatusPolicy.needsApproval(AssessmentStatus.approved));
    assert(StatusPolicy.needsApproval(FailureModeStatus.accepted) && StatusPolicy.needsApproval(EquipmentStatus.decommissioned));
    assert(!StatusPolicy.needsApproval(AssessmentStatus.completed) && !StatusPolicy.needsApproval(FailureModeStatus.mitigated));
    assert(StatusPolicy.needsEdit(FailureModeStatus.closed) && !StatusPolicy.needsEdit(FailureModeStatus.mitigated));
    static assert(editScopeOf!FailureMode == Scope.Collaborate && editScopeOf!Equipment == Scope.Edit);
    static assert(deleteScopeOf!FailureMode == Scope.Edit && deleteScopeOf!Location == Scope.Edit);
    static assert(isLockedWhenReleased!Instruction && !isLockedWhenReleased!Model);
    static assert(isLockedWhenApproved!Assessment && !isLockedWhenApproved!FailureMode);

    Principal technician;
    technician.userId = "u0";
    technician.scopes = [Scope.Display, Scope.Collaborate];
    Principal engineer;
    engineer.userId = "u1";
    engineer.scopes = [Scope.Display, Scope.Collaborate, Scope.Edit];
    Principal manager = engineer;
    manager.scopes ~= Scope.Approve;

    // Approving an assessment is a decision.
    Assessment a, b;
    a.id = "ASM-1";
    a.status = AssessmentStatus.completed;
    b = a;
    b.status = AssessmentStatus.approved;
    bool denied;
    try StatusPolicy.check(a, b, engineer); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(a, b, manager);

    // Released instructions are locked: an unchanged re-save is fine, a change is not.
    Instruction r1, r2;
    r1.id = "INS-1";
    r1.status = ReleaseStatus.released;
    r2 = r1;
    StatusPolicy.check(r1, r2, engineer);
    r2.steps = "Shortcut";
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

    // Technicians report and mitigate failure modes, but closing needs Edit and accepting a risk needs Approve.
    FailureMode f1, f2;
    f1.id = "FM-1";
    f1.status = FailureModeStatus.mitigated;
    f2 = f1;
    f2.status = FailureModeStatus.closed;
    denied = false;
    try StatusPolicy.check(f1, f2, technician); catch (AccessDeniedException) denied = true;
    assert(denied);
    StatusPolicy.check(f1, f2, engineer);
    f1.status = FailureModeStatus.accepted;
    f2 = f1;
    f2.status = FailureModeStatus.analyzed;                // reopening an accepted risk
    denied = false;
    try StatusPolicy.check(f1, f2, engineer); catch (AccessDeniedException) denied = true;
    assert(denied);

    // Decommissioned equipment is sealed.
    Equipment e1, e2;
    e1.id = "EQ-1";
    e1.status = EquipmentStatus.decommissioned;
    e2 = e1;
    StatusPolicy.check(e1, e2, engineer);
    e2.name = "changed";
    bool sealed;
    try StatusPolicy.check(e1, e2, manager); catch (ConflictException) sealed = true;
    assert(sealed);

    // New objects cannot skip decisions or start in a terminal status.
    Model m;
    m.status = ModelStatus.published;
    bool rejected;
    try StatusPolicy.checkInitial(m, engineer); catch (AccessDeniedException) rejected = true;
    assert(rejected);
    StatusPolicy.checkInitial(m, manager);
    m.status = ModelStatus.obsolete;
    rejected = false;
    try StatusPolicy.checkInitial(m, manager); catch (ConflictException) rejected = true;
    assert(rejected);
}
