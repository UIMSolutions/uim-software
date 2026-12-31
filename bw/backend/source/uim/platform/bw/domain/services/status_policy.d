/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.bw.domain.entities;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.exceptions;
import uim.platform.bw.domain.types;

@safe:

/// Objects that are frozen once they reached a terminal state (obsolete objects, finished run logs).
enum isSealable(T) = isEntity!T && __traits(hasMember, T, "status");

/// Logs written by the system or external schedulers: they may be created in a final state.
enum isLog(T) = is(T == RunLog);

/// Kept for the generic interactor: no entity is an immutable posting from the start.
enum isPosting(T) = false;

/// Scope needed to create, change and delete objects of an entity set (Edit unless the entity names another).
template editScopeOf(T) {
    static if (__traits(hasMember, T, "editScope"))
        enum Scope editScopeOf = T.editScope;
    else
        enum Scope editScopeOf = Scope.Edit;
}

/// True if both versions are equal apart from the modification stamps.
bool sameExceptStamps(T)(const ref T a, const ref T b) {
    import std.traits : FieldNameTuple;

    static foreach (name; FieldNameTuple!T)
        static if (name != "modifiedBy" && name != "modifiedAt")
            if (__traits(getMember, a, name) != __traits(getMember, b, name))
                return false;
    return true;
}

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
struct StatusPolicy {
    static bool allowed(ObjectStatus from, ObjectStatus to) pure {
        if (from == to) return true;
        with (ObjectStatus) final switch (from) {
        case draft:      return to == active;
        case active:     return [revised, obsolete].canFind(to);
        case revised:    return [active, obsolete].canFind(to);
        case obsolete: return false;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ObjectStatus))
            return status == E.obsolete;
        else static if (is(E == RunStatus))
            return status == E.succeeded || status == E.warning || status == E.failed;
        else
            return false;
    }

    /// True for objects in productive use (loads, query execution, lineage checks).
    static bool isUsable(ObjectStatus status) pure nothrow {
        return status == ObjectStatus.active || status == ObjectStatus.revised;
    }

    /// Status values that may only be set by a principal with the Approve scope (governance decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == ObjectStatus))
            return status == E.active || status == E.obsolete;
        else
            return false;
    }

    /// Checks a change of an entity. Throws on violation.
    static void check(T)(const ref T before, const ref T after, const ref Principal actor) if (isEntity!T) {
        static if (isSealable!T) {
            if (before.id.length && isTerminal(before.status)) {
                if (!sameExceptStamps(before, after))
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

    /// Checks the initial status of a newly created entity: activation cannot be skipped, and objects with a
    /// state machine cannot start in a terminal state (logs excepted).
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            alias E = Unqual!(typeof(T.status));
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
            static if (!isLog!T)
                if (isTerminal(value.status) && value.status != E.init)
                    throw new ConflictException("error.transition", [E.init.to!string, value.status.to!string]);
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(ObjectStatus.draft, ObjectStatus.active));
    assert(!StatusPolicy.allowed(ObjectStatus.draft, ObjectStatus.revised));
    assert(StatusPolicy.allowed(ObjectStatus.revised, ObjectStatus.active));
    assert(!StatusPolicy.allowed(ObjectStatus.obsolete, ObjectStatus.active));
    assert(StatusPolicy.needsApproval(ObjectStatus.active) && StatusPolicy.needsApproval(ObjectStatus.obsolete));
    assert(!StatusPolicy.needsApproval(ObjectStatus.revised));
    assert(StatusPolicy.isUsable(ObjectStatus.revised) && !StatusPolicy.isUsable(ObjectStatus.draft));
    static assert(editScopeOf!InfoObject == Scope.Edit);
    static assert(editScopeOf!ProcessChain == Scope.Integrate);
    static assert(editScopeOf!BwQuery == Scope.Analyze);
    static assert(editScopeOf!AnalysisAuthorization == Scope.Admin);

    Principal modeler;
    modeler.userId = "u1";
    modeler.scopes = [Scope.Display, Scope.Edit];
    InfoObject a, b;
    a.id = "IO-1";
    b = a;
    b.status = ObjectStatus.active;
    bool denied;
    try StatusPolicy.check(a, b, modeler); catch (AccessDeniedException) denied = true;
    assert(denied);
    Principal architect = modeler;
    architect.scopes ~= Scope.Approve;
    StatusPolicy.check(a, b, architect);

    // Deprecated objects are sealed, an unchanged re-save is fine.
    InfoObject d1, d2;
    d1.id = "IO-2";
    d1.status = ObjectStatus.obsolete;
    d2 = d1;
    StatusPolicy.check(d1, d2, modeler);
    d2.name = "changed";
    bool sealed;
    try StatusPolicy.check(d1, d2, architect); catch (ConflictException) sealed = true;
    assert(sealed);

    // Finished run logs are sealed; logs may be created finished.
    RunLog r1, r2;
    r1.id = "RUN-1";
    r1.status = RunStatus.succeeded;
    r2 = r1;
    r2.records = 5;
    sealed = false;
    try StatusPolicy.check(r1, r2, architect); catch (ConflictException) sealed = true;
    assert(sealed);
    StatusPolicy.checkInitial(r1, modeler);

    // New objects cannot skip the activation.
    InfoObject fresh;
    fresh.status = ObjectStatus.active;
    bool rejected;
    try StatusPolicy.checkInitial(fresh, modeler); catch (AccessDeniedException) rejected = true;
    assert(rejected);
    StatusPolicy.checkInitial(fresh, architect);
}
