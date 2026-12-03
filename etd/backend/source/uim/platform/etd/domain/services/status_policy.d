/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.services.status_policy;

import std.algorithm.searching : canFind;
import std.conv : to;
import std.traits : Unqual;
import uim.platform.etd.domain.entities;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.exceptions;
import uim.platform.etd.domain.types;

@safe:

/// Lifecycle rules: which status changes are allowed and which require the Approve scope.
/// Incidents and detection rules follow explicit state machines; all other objects may move freely
/// between their states until they reach a terminal state.
struct StatusPolicy {
    /// Incident response (NIST SP 800-61). Phases may be skipped forward, never backward, except that a
    /// recurring threat re-opens the investigation.
    static bool allowed(IncidentStatus from, IncidentStatus to) pure {
        if (from == to) return true;
        with (IncidentStatus) final switch (from) {
        case open:          return [triaged, investigating, falsePositive].canFind(to);
        case triaged:       return [investigating, contained, falsePositive].canFind(to);
        case investigating: return [contained, falsePositive].canFind(to);
        case contained:     return [eradicated, recovered, investigating].canFind(to);
        case eradicated:    return [recovered, closed, investigating].canFind(to);
        case recovered:     return [closed, investigating].canFind(to);
        case closed:        return false;
        case falsePositive: return [investigating].canFind(to);
        }
    }

    static bool allowed(RuleStatus from, RuleStatus to) pure {
        if (from == to) return true;
        with (RuleStatus) final switch (from) {
        case draft:    return [testing, active, retired].canFind(to);
        case testing:  return [active, draft, retired].canFind(to);
        case active:   return [disabled, testing].canFind(to);
        case disabled: return [active, testing, retired].canFind(to);
        case retired:  return false;
        }
    }

    /// Terminal states of the free-form lifecycles.
    static bool isTerminal(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == AlertStatus))
            return status == E.closed;
        else static if (is(E == LogSourceStatus))
            return status == E.retired;
        else static if (is(E == EventStatus))
            return status == E.archived;
        else static if (is(E == IndicatorStatus))
            return status == E.revoked;
        else static if (is(E == IncidentStatus))
            return status == E.closed;
        else static if (is(E == RuleStatus))
            return status == E.retired;
        else
            return false;
    }

    /// Status values that may only be set by a principal with the Approve scope: rule activation,
    /// allow-listing of indicators and the false-positive verdict on incidents. Closing high / critical
    /// incidents is checked in `check` because it depends on the severity.
    static bool needsApproval(Q)(Q status) pure {
        alias E = Unqual!Q;
        static if (is(E == RuleStatus))
            return status == E.active;
        else static if (is(E == IndicatorStatus))
            return status == E.allowListed;
        else static if (is(E == IncidentStatus))
            return status == E.falsePositive;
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
            static if (is(T == Incident)) {
                if (after.status == IncidentStatus.closed && after.severity >= Severity.high && !actor.has(Scope.Approve))
                    throw new AccessDeniedException(Scope.Approve.to!string);
            }
        }
    }

    /// Checks the initial status of a newly created entity: approval states cannot be skipped.
    static void checkInitial(T)(const ref T value, const ref Principal actor) if (isEntity!T) {
        static if (__traits(hasMember, T, "status")) {
            if (needsApproval(value.status) && !actor.has(Scope.Approve))
                throw new AccessDeniedException(Scope.Approve.to!string);
            static if (is(T == Incident)) {
                if (value.status == IncidentStatus.closed)
                    throw new ConflictException("error.transition", ["-", value.status.to!string]);
            }
        }
    }
}

unittest {
    assert(StatusPolicy.allowed(IncidentStatus.open, IncidentStatus.triaged));
    assert(StatusPolicy.allowed(IncidentStatus.recovered, IncidentStatus.closed));
    assert(!StatusPolicy.allowed(IncidentStatus.open, IncidentStatus.closed));
    assert(!StatusPolicy.allowed(IncidentStatus.closed, IncidentStatus.investigating));
    assert(StatusPolicy.allowed(RuleStatus.testing, RuleStatus.active));
    assert(!StatusPolicy.allowed(RuleStatus.retired, RuleStatus.active));
    assert(StatusPolicy.isTerminal(AlertStatus.closed));
    assert(!StatusPolicy.isTerminal(AlertStatus.escalated));
    assert(StatusPolicy.needsApproval(RuleStatus.active));

    Principal analyst;
    analyst.userId = "u1";
    analyst.scopes = [Scope.Display, Scope.Edit];
    DetectionRule a, b;
    a.status = RuleStatus.testing;
    b.status = RuleStatus.active;
    bool denied;
    try StatusPolicy.check(a, b, analyst); catch (AccessDeniedException) denied = true;
    assert(denied);

    Incident i1, i2;
    i1.status = IncidentStatus.recovered;
    i1.severity = Severity.critical;
    i2 = i1;
    i2.status = IncidentStatus.closed;
    denied = false;
    try StatusPolicy.check(i1, i2, analyst); catch (AccessDeniedException) denied = true;
    assert(denied);
    i1.severity = i2.severity = Severity.low;
    StatusPolicy.check(i1, i2, analyst);

    Alert c1, c2;
    c1.status = AlertStatus.closed;
    c2.status = AlertStatus.open;
    bool conflict;
    try StatusPolicy.check(c1, c2, analyst); catch (ConflictException) conflict = true;
    assert(conflict);
}
