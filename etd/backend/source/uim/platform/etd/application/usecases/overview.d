/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import std.datetime.systime : SysTime;
import vibe.data.json : Json;
import uim.platform.etd.application.services;
import uim.platform.etd.application.usecases.incident_response;
import uim.platform.etd.domain;
import uim.platform.etd.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Repositories the overview reads from.
struct OverviewSources {
    IRepository!Incident incidents;
    IRepository!Alert alerts;
    IRepository!DetectionRule rules;
    IRepository!ThreatIndicator indicators;
    IRepository!SecurityEvent events;
    IRepository!LogSource sources;
}

/// Security monitoring overview (launchpad): tile KPIs, attention items, response metrics
/// (MTTC / MTTR), MITRE ATT&CK coverage and the open incidents with their closure assessment.
class OverviewUseCase {
    private KpiSource[] tiles;
    private OverviewSources src;
    private IncidentResponseUseCase response;
    private IClock clock;

    this(KpiSource[] tiles, OverviewSources src, IncidentResponseUseCase response, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.response = response;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;

        auto tileArr = Json.emptyArray;
        foreach (t; tiles) {
            auto counts = t.statusCounts(actor);
            long total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; counts) {
                total += n;
                byStatus[status] = cast(long) n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = byStatus;
            tileArr ~= tile;
        }

        auto incidents = src.incidents.findAll(tenant);
        auto alerts = src.alerts.findAll(tenant);
        auto rules = src.rules.findAll(tenant);
        immutable since24h = clock.iso(clock.nowUnix() - 24 * 3600);

        auto attention = Json.emptyObject;
        attention["criticalAlerts"] = cast(long) alerts.count!(a => a.severity >= Severity.high && ClosureGate.isOpen(a));
        attention["unassignedAlerts"] = cast(long) alerts.count!(a => !a.assignedTo.length && ClosureGate.isOpen(a));
        attention["openIncidents"] = cast(long) incidents.count!(i => isActive(i));
        attention["criticalIncidents"] = cast(long) incidents.count!(i => isActive(i) && i.severity == Severity.critical);
        attention["silentSources"] = cast(long) src.sources.findAll(tenant)
            .count!(s => s.status == LogSourceStatus.silent || s.status == LogSourceStatus.error);
        attention["expiredIndicators"] = cast(long) src.indicators.findAll(tenant)
            .count!(i => i.status == IndicatorStatus.active && i.validUntil.length && i.validUntil < clock.nowIso()[0 .. 10]);

        auto detection = Json.emptyObject;
        auto events = src.events.findAll(tenant);
        detection["events24h"] = cast(long) events.count!(e => e.occurredAt >= since24h);
        detection["correlated24h"] = cast(long) events.count!(e => e.occurredAt >= since24h && e.status == EventStatus.correlated);
        detection["activeRules"] = cast(long) rules.count!(r => r.status == RuleStatus.active);
        detection["activeIndicators"] = cast(long) src.indicators.findAll(tenant).count!(i => i.status == IndicatorStatus.active);
        long falsePositives, triaged;
        foreach (a; alerts) {
            if (a.status == AlertStatus.falsePositive) falsePositives++;
            if (!ClosureGate.isOpen(a)) triaged++;
        }
        detection["falsePositiveRate"] = triaged ? 100.0 * falsePositives / triaged : 0.0;

        auto response_ = Json.emptyObject;
        double containSum = 0, resolveSum = 0;
        long containN, resolveN;
        foreach (i; incidents) {
            auto c = hoursBetween(i.detectedAt, i.containedAt);
            if (c >= 0) { containSum += c; containN++; }
            if (i.status == IncidentStatus.closed) {
                auto r = hoursBetween(i.detectedAt, i.closedAt);
                if (r >= 0) { resolveSum += r; resolveN++; }
            }
        }
        response_["meanTimeToContainHours"] = containN ? containSum / containN : 0.0;
        response_["meanTimeToResolveHours"] = resolveN ? resolveSum / resolveN : 0.0;
        response_["closedIncidents"] = resolveN;

        auto coverage = Json.emptyObject;
        foreach (r; rules)
            if (r.status == RuleStatus.active && r.mitreTactic.length) {
                auto key = r.mitreTactic;
                coverage[key] = (key in coverage ? coverage[key].get!long : 0) + 1;
            }

        auto open = incidents.filter!(i => isActive(i)).array;
        open.sort!((a, b) => a.severity != b.severity ? a.severity > b.severity : a.detectedAt < b.detectedAt);
        auto incidentArr = Json.emptyArray;
        foreach (i; open.length > 5 ? open[0 .. 5] : open) {
            auto j = Json.emptyObject;
            j["id"] = i.id;
            j["title"] = i.title;
            j["severity"] = i.severity.to!string;
            j["status"] = i.status.to!string;
            j["assignedTo"] = i.assignedTo;
            j["detectedAt"] = i.detectedAt;
            j["assessment"] = assessmentView(response.evaluate(i));
            incidentArr ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["attention"] = attention;
        j["detection"] = detection;
        j["response"] = response_;
        j["mitreCoverage"] = coverage;
        j["incidents"] = incidentArr;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    private static bool isActive(const ref Incident i) pure nothrow {
        return i.status != IncidentStatus.closed && i.status != IncidentStatus.falsePositive;
    }
}

/// Hours between two ISO-8601 timestamps; -1 if one is missing or invalid.
double hoursBetween(string fromIso, string toIso) @trusted {
    if (!fromIso.length || !toIso.length) return -1;
    try {
        auto d = SysTime.fromISOExtString(toIso) - SysTime.fromISOExtString(fromIso);
        return d.total!"seconds" / 3600.0;
    } catch (Exception) {
        return -1;
    }
}

unittest {
    assert(hoursBetween("2026-12-01T08:00:00Z", "2026-12-01T10:30:00Z") == 2.5);
    assert(hoursBetween("", "2026-12-01T10:30:00Z") == -1);
}
