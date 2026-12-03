/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.services.correlation;

import std.algorithm.searching : endsWith, startsWith;
import std.string : toLower, strip;
import uim.platform.etd.domain.entities;
import uim.platform.etd.domain.enumerations;

@safe:

/// Pure correlation logic: which detection rules and threat indicators does a security event hit?
struct Correlation {
    /// True if the rule's event type pattern matches the event type ("logon.*" is a prefix match).
    static bool matchesType(string pattern, string eventType) pure {
        auto p = pattern.strip.toLower;
        auto t = eventType.strip.toLower;
        if (p == "*") return true;
        if (p.endsWith("*")) return t.startsWith(p[0 .. $ - 1]);
        return p == t;
    }

    /// Active rules whose pattern matches the event.
    static const(DetectionRule)[] candidateRules(const ref SecurityEvent event, const(DetectionRule)[] rules) pure {
        const(DetectionRule)[] result;
        foreach (ref r; rules)
            if (r.status == RuleStatus.active && matchesType(r.eventType, event.eventType))
                result ~= r;
        return result;
    }

    /// The first active, unexpired indicator that matches the source IP, the acting user or the target object.
    /// `today` is yyyy-mm-dd. Allow-listed values suppress a match.
    static bool matchIndicator(const ref SecurityEvent event, const(ThreatIndicator)[] indicators, string today,
        out ThreatIndicator hit) pure {
        string[] observed;
        foreach (v; [event.sourceIp, event.actorUser, event.targetObject])
            if (v.strip.length) observed ~= v.strip.toLower;
        if (!observed.length) return false;

        foreach (ref i; indicators)
            if (i.status == IndicatorStatus.allowListed && contains(observed, i.value))
                return false;
        foreach (ref i; indicators) {
            if (i.status != IndicatorStatus.active) continue;
            if (i.validUntil.length && i.validUntil < today) continue;
            if (contains(observed, i.value)) {
                hit = cast(ThreatIndicator) i;
                return true;
            }
        }
        return false;
    }

    /// Severity of an alert: the higher of rule / indicator severity and event severity.
    static Severity alertSeverity(Severity a, Severity b) pure nothrow {
        return a > b ? a : b;
    }

    private static bool contains(const string[] observed, string value) pure {
        auto v = value.strip.toLower;
        foreach (o; observed) if (o == v) return true;
        return false;
    }
}

unittest {
    assert(Correlation.matchesType("logon.*", "LOGON.failed"));
    assert(Correlation.matchesType("rfc.call", "rfc.call"));
    assert(!Correlation.matchesType("rfc.call", "rfc.callback"));

    SecurityEvent e;
    e.eventType = "logon.failed";
    e.sourceIp = "198.51.100.22";
    DetectionRule active, draft;
    active.eventType = "logon.*";
    active.status = RuleStatus.active;
    draft.eventType = "logon.failed";
    assert(Correlation.candidateRules(e, [active, draft]).length == 1);

    ThreatIndicator ioc, expired, hit;
    ioc.value = "198.51.100.22";
    expired.value = "198.51.100.22";
    expired.validUntil = "2020-01-01";
    assert(!Correlation.matchIndicator(e, [expired], "2026-12-03", hit));
    assert(Correlation.matchIndicator(e, [expired, ioc], "2026-12-03", hit) && hit.validUntil == "");

    ThreatIndicator allow;
    allow.value = "198.51.100.22";
    allow.status = IndicatorStatus.allowListed;
    assert(!Correlation.matchIndicator(e, [ioc, allow], "2026-12-03", hit));
    assert(Correlation.alertSeverity(Severity.low, Severity.high) == Severity.high);
}
