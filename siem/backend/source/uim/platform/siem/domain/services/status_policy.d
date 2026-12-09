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

/// Objects that are frozen once they reached a terminal state (closed incidents, false positives, archived events).
enum isSealable(T) = is(T == Incident) || is(T == Alert) || is(T == SecurityEvent);

/// Evidence: once received, only the status and the suppression reason of an event may change.
enum isPosting(T) = is(T == SecurityEvent);

/// Scope needed to create, change and delete objects of an entity set (Edit unless the entity names another).
template editScopeOf(T) {
    static if (__traits(hasMember, T, "editScope"))
        enum Scope editScopeOf = T.editScope;
    else
        enum Scope editScopeOf = Scope.Edit;
}

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
struct StatusPolicy {
    static bool allowed(AlertStatus from, AlertStatus to) pure {
        if (from == to) return true;
        with (AlertStatus) final switch (from) {
        case open:          return [acknowledged, investigating, escalated, resolved, falsePositive].canFind(to);
        case acknowledged:  return [open, investigating, escalated, resolved, falsePositive].canFind(to);
        case investigating: return [acknowledged, escalated, resolved, falsePositive].canFind(to);
        case escalated:     return [investigating, resolved].canFind(to);
        case resolved:      return [investigating].canFind(to);       // reopen
        case falsePositive: return false;
        }
    }

    static bool allowed(IncidentStatus from, IncidentStatus to) pure {
        if (from == to) return true;
        with (IncidentStatus) final switch (from) {
        case open:          return [investigating, contained, closed].canFind(to);
        case investigating: return [open, contained, closed].canFind(to);
        case contained:     return [investigating, eradicated, closed].canFind(to);
        case eradicated:    return [contained, recovered, closed].canFind(to);
        case recovered:     return [eradicated, closed].canFind(to);
        case closed:        return false;
        }
    }

    static bool allowed(RuleStatus from, RuleStatus to) pure {
        if (from == to) return true;
        with (RuleStatus) final switch (from) {
        case draft:    return [testing, enabled, retired].canFind(to);
        case testing:  return [draft, enabled, retired].canFind(to);
        case enabled:  return [testing, disabled].canFind(to);
        case disabled: return [draft, testing, enabled, retired].canFind(to);
        case retired:  return false;
        }
    }

    static bool allowed(EventStatus from, EventStatus to) pure {
        if (from == to) return true;
        with (EventStatus) final switch (from) {
        case received:   return [processed, correlated, suppressed, archived].canFind(to);
        case processed:  return [correlated, suppressed, archived].canFind(to);
        case correlated: return [suppressed, archived].canFind(to);
        case suppressed: return [processed, archived].canFind(to);
        case archived:   return false;
        }
    }

    /// Terminal states.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == AlertStatus))
            return status == E.falsePositive;
        else static if (is(E == IncidentStatus))
            return status == E.closed;
        else static if (is(E == RuleStatus))
            return status == E.retired;
        else static if (is(E == EventStatus))
            return status == E.archived;
        else static if (is(E == IndicatorStatus))
            return status == E.revoked;
        else static if (is(E == AssetStatus))
            return status == E.decommissioned;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope (SOC decisions).
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == RuleStatus))
            return status == E.enabled;
        else static if (is(E == IncidentStatus))
            return status == E.closed;
        else static if (is(E == IndicatorStatus))
            return status == E.revoked;
        else static if (is(E == AssetStatus))
            return status == E.decommissioned;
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
                    if (!isTerminal(before.status)) {
                        a.status = b.status;
                        a.suppressionReason = b.suppressionReason;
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

    /// Checks the initial status of a newly created entity: SOC decisions cannot be skipped, and objects with a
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
    assert(StatusPolicy.allowed(AlertStatus.open, AlertStatus.acknowledged));
    assert(!StatusPolicy.allowed(AlertStatus.falsePositive, AlertStatus.open));
    assert(StatusPolicy.allowed(AlertStatus.resolved, AlertStatus.investigating));
    assert(StatusPolicy.allowed(IncidentStatus.contained, IncidentStatus.eradicated));
    assert(!StatusPolicy.allowed(IncidentStatus.open, IncidentStatus.recovered));
    assert(!StatusPolicy.allowed(RuleStatus.retired, RuleStatus.draft));
    assert(StatusPolicy.needsApproval(RuleStatus.enabled) && StatusPolicy.needsApproval(IncidentStatus.closed));
    assert(!StatusPolicy.needsApproval(AlertStatus.resolved));
    static assert(editScopeOf!CorrelationRule == Scope.Engineer);
    static assert(editScopeOf!Incident == Scope.Respond);
    static assert(editScopeOf!Alert == Scope.Edit);

    Principal engineer;
    engineer.userId = "u1";
    engineer.scopes = [Scope.Display, Scope.Edit, Scope.Engineer];
    CorrelationRule a, b;
    a.status = RuleStatus.testing;
    b.status = RuleStatus.enabled;
    bool denied;
    try StatusPolicy.check(a, b, engineer); catch (AccessDeniedException) denied = true;
    assert(denied);
    Principal manager = engineer;
    manager.scopes ~= Scope.Approve;
    StatusPolicy.check(a, b, manager);

    // Events are evidence: only the status (and the suppression reason) change.
    SecurityEvent e1, e2;
    e1.id = "EV-1";
    e1.message = "login failed";
    e2 = e1;
    e2.message = "login ok";
    bool sealed;
    try StatusPolicy.check(e1, e2, manager); catch (ConflictException) sealed = true;
    assert(sealed);
    e2 = e1;
    e2.status = EventStatus.suppressed;
    e2.suppressionReason = "scanner";
    StatusPolicy.check(e1, e2, engineer);

    // Closed incidents are sealed, an unchanged re-save is fine.
    Incident c1, c2;
    c1.id = "INC-1";
    c1.status = IncidentStatus.closed;
    c2 = c1;
    StatusPolicy.check(c1, c2, engineer);
    c2.summary = "changed";
    sealed = false;
    try StatusPolicy.check(c1, c2, manager); catch (ConflictException) sealed = true;
    assert(sealed);

    // New objects cannot skip approvals or start terminal.
    Incident done;
    done.status = IncidentStatus.closed;
    bool rejected;
    try StatusPolicy.checkInitial(done, engineer); catch (AccessDeniedException) rejected = true;
    assert(rejected);
    rejected = false;
    try StatusPolicy.checkInitial(done, manager); catch (ConflictException) rejected = true;
    assert(rejected);
}
