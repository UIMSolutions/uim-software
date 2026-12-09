/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.services.detection_engine;

import std.algorithm : max, min;
import std.algorithm.searching : canFind, endsWith, startsWith;
import std.conv : to;
import std.string : strip, toLower;
import std.traits : FieldNameTuple;
import uim.platform.siem.domain.entities;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.services.validator : isoToUnix;

@safe:

/// Correlation and threat intelligence matching (pure business rules, no I/O): does an event match a rule or an
/// indicator, how are events grouped, when does a threshold rule fire, how risky is an alert, which response
/// time applies to an incident.
struct DetectionEngine {
    /// Rule states that evaluate events (testing rules count hits but raise no alerts).
    static bool evaluates(RuleStatus s) pure nothrow {
        return s == RuleStatus.enabled || s == RuleStatus.testing;
    }

    /// True if the event fulfils the conditions of the rule (threat intelligence rules match sightings, not
    /// events).
    static bool matches(const ref CorrelationRule r, const ref SecurityEvent e) pure {
        if (!evaluates(r.status) || r.ruleType == RuleType.threatIntel)
            return false;
        if (e.severity < r.minSeverity)
            return false;
        if (r.matchCategory.strip.length && !same(r.matchCategory, e.category))
            return false;
        if (r.matchEventType.strip.length && !same(r.matchEventType, e.eventType))
            return false;
        if (r.matchField.strip.length)
            return compare(fieldValue(e, r.matchField.strip), r.matchOperator, r.matchValue);
        return true;
    }

    /// Case-insensitive comparison of an event attribute with the rule value.
    static bool compare(string actual, MatchOperator op, string expected) pure {
        auto a = actual.strip.toLower, x = expected.strip.toLower;
        final switch (op) {
        case MatchOperator.equals: return a == x;
        case MatchOperator.notEquals: return a != x;
        case MatchOperator.contains: return x.length > 0 && a.canFind(x);
        case MatchOperator.startsWith: return x.length > 0 && a.startsWith(x);
        case MatchOperator.endsWith: return x.length > 0 && a.endsWith(x);
        }
    }

    /// Text of an event attribute by name ("" for unknown names).
    static string fieldValue(const ref SecurityEvent e, string field) pure {
        switch (field) {
            static foreach (name; FieldNameTuple!SecurityEvent) {
        case name:
                return __traits(getMember, e, name).to!string;
            }
        default:
            return "";
        }
    }

    /// True if the name is an attribute of security events (rule conditions).
    static bool isEventField(string field) pure nothrow {
        switch (field) {
            static foreach (name; FieldNameTuple!SecurityEvent) {
        case name:
                return true;
            }
        default:
            return false;
        }
    }

    /// Value of the group-by attribute ("" for GroupBy.none).
    static string groupKey(GroupBy g, const ref SecurityEvent e) pure nothrow {
        final switch (g) {
        case GroupBy.none: return "";
        case GroupBy.sourceIp: return e.sourceIp;
        case GroupBy.destinationIp: return e.destinationIp;
        case GroupBy.username: return e.username;
        case GroupBy.hostname: return e.hostname;
        case GroupBy.assetId: return e.assetId;
        }
    }

    /// Matching events of the same group within the rule's window that ends at `event` (the event included,
    /// if it is part of `history`).
    static size_t countInWindow(const ref CorrelationRule r, const SecurityEvent[] history, const ref SecurityEvent event) pure {
        immutable end = isoToUnix(event.timestamp);
        if (end == long.min)
            return 0;
        immutable start = end - r.windowSeconds;
        immutable key = groupKey(r.groupBy, event);
        size_t n;
        foreach (ref h; history) {
            if (groupKey(r.groupBy, h) != key || !matches(r, h))
                continue;
            immutable t = isoToUnix(h.timestamp);
            if (t != long.min && t >= start && t <= end)
                n++;
        }
        return n;
    }

    /// True if `count` matching events (in the window) raise an alert.
    static bool fires(const ref CorrelationRule r, size_t count) pure nothrow {
        if (r.status != RuleStatus.enabled)
            return false;
        return r.ruleType == RuleType.threshold ? count >= max(1, r.threshold) : count >= 1;
    }

    /// True if the indicator is in force at `nowIso`.
    static bool inForce(const ref ThreatIndicator i, string nowIso) pure {
        return i.status == IndicatorStatus.active && (!i.validUntil.length || isoToUnix(i.validUntil) > isoToUnix(nowIso));
    }

    /// True if the event shows the indicator (sighting).
    static bool sighted(const ref ThreatIndicator i, const ref SecurityEvent e, string nowIso) pure {
        if (!inForce(i, nowIso))
            return false;
        auto v = i.value.strip.toLower;
        if (!v.length)
            return false;
        final switch (i.indicatorType) {
        case IndicatorType.ip:
            return same(e.sourceIp, v) || same(e.destinationIp, v);
        case IndicatorType.domain:
            auto host = e.hostname.toLower, url = e.url.toLower;
            return host == v || host.endsWith("." ~ v) || url.canFind("://" ~ v) || url.canFind("." ~ v ~ "/");
        case IndicatorType.url:
            return e.url.toLower.canFind(v);
        case IndicatorType.fileHash:
            return same(e.fileHash, v);
        case IndicatorType.email:
            return same(e.email, v);
        case IndicatorType.fileName:
            return same(e.fileName, v);
        case IndicatorType.userAgent:
            return e.userAgent.toLower.canFind(v);
        }
    }

    /// Risk score 0..100 of an alert: base value of the severity, raised by the criticality of the asset.
    static long riskScore(Severity s, bool hasAsset, AssetCriticality c) pure nothrow {
        static immutable long[] base = [10, 25, 50, 70, 85];
        static immutable long[] bonus = [0, 5, 10, 15];
        return min(100, base[s] + (hasAsset ? bonus[c] : 0));
    }

    /// Response time of an incident in hours (SLA).
    static long slaHours(Severity s) pure nothrow {
        final switch (s) {
        case Severity.critical: return 4;
        case Severity.high: return 24;
        case Severity.medium: return 72;
        case Severity.low: return 168;
        case Severity.informational: return 336;
        }
    }

    /// Alert states that still need work.
    static bool isOpen(AlertStatus s) pure nothrow {
        return s == AlertStatus.open || s == AlertStatus.acknowledged || s == AlertStatus.investigating;
    }

    /// Incident states before closing.
    static bool isActive(IncidentStatus s) pure nothrow {
        return s != IncidentStatus.closed;
    }

    private static bool same(string a, string b) pure {
        return a.strip.toLower == b.strip.toLower;
    }
}

unittest {
    CorrelationRule r;
    r.status = RuleStatus.enabled;
    r.ruleType = RuleType.threshold;
    r.matchCategory = "authentication";
    r.matchField = "outcome";
    r.matchValue = "failure";
    r.threshold = 3;
    r.windowSeconds = 60;
    r.groupBy = GroupBy.sourceIp;

    SecurityEvent e;
    e.category = "Authentication";
    e.outcome = EventOutcome.failure;
    e.sourceIp = "10.0.0.5";
    e.timestamp = "2026-12-09T10:00:00Z";
    assert(DetectionEngine.matches(r, e));
    auto ok = e;
    ok.outcome = EventOutcome.success;
    assert(!DetectionEngine.matches(r, ok));
    r.minSeverity = Severity.medium;
    assert(!DetectionEngine.matches(r, e));
    r.minSeverity = Severity.informational;

    SecurityEvent[] history;
    foreach (i, t; ["2026-12-09T09:58:00Z", "2026-12-09T09:59:10Z", "2026-12-09T09:59:30Z", "2026-12-09T10:00:00Z"]) {
        auto h = e;
        h.timestamp = t;
        history ~= h;
    }
    auto other = e;
    other.sourceIp = "10.0.0.9";
    history ~= other;
    assert(DetectionEngine.countInWindow(r, history, e) == 3);   // 09:58 is outside, other IP is another group
    assert(DetectionEngine.fires(r, 3) && !DetectionEngine.fires(r, 2));
    r.status = RuleStatus.testing;
    assert(DetectionEngine.matches(r, e) && !DetectionEngine.fires(r, 3));

    ThreatIndicator i;
    i.indicatorType = IndicatorType.domain;
    i.value = "evil.example";
    SecurityEvent d;
    d.url = "https://cdn.evil.example/payload.bin";
    assert(DetectionEngine.sighted(i, d, "2026-12-09T10:00:00Z"));
    i.validUntil = "2026-12-01T00:00:00Z";
    assert(!DetectionEngine.sighted(i, d, "2026-12-09T10:00:00Z"));
    i.validUntil = "";
    i.indicatorType = IndicatorType.ip;
    i.value = "203.0.113.7";
    d.destinationIp = "203.0.113.7";
    assert(DetectionEngine.sighted(i, d, "2026-12-09T10:00:00Z"));
    i.status = IndicatorStatus.revoked;
    assert(!DetectionEngine.sighted(i, d, "2026-12-09T10:00:00Z"));

    assert(DetectionEngine.riskScore(Severity.critical, true, AssetCriticality.critical) == 100);
    assert(DetectionEngine.riskScore(Severity.medium, false, AssetCriticality.critical) == 50);
    assert(DetectionEngine.slaHours(Severity.critical) == 4);
    assert(DetectionEngine.isEventField("outcome") && !DetectionEngine.isEventField("bogus"));
}
