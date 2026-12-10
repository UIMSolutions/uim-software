/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.application.usecases.overview;

import std.algorithm : canFind, count, filter, max, min, sort;
import std.array : array;
import std.conv : to;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.siem.application.services;
import uim.platform.siem.application.usecases.security_operations;
import uim.platform.siem.domain;
import uim.platform.siem.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// A situation that needs attention: launchpad "needs attention" card, the attention section of the
/// notification center and the alert cards of the web UI. `entitySet`, `status` and `filter` (field=value)
/// name the list report it opens.
struct Attention {
    string key;
    string entitySet;
    string status;
    string filter;
    string severity;    /// Error | Warning | Information (Fiori message types)
    string icon;        /// SAP icon
}

/// Situations in order of severity.
static immutable Attention[] attentionCatalog = [
    Attention("criticalAlerts", "alerts", "", "severity=critical", "Error", "sap-icon://alert"),
    Attention("slaBreachedIncidents", "incidents", "", "slaBreached=true", "Error", "sap-icon://lateness"),
    Attention("unassignedAlerts", "alerts", "open", "", "Warning", "sap-icon://employee-rejections"),
    Attention("highAlerts", "alerts", "", "severity=high", "Warning", "sap-icon://warning"),
    Attention("activeIncidents", "incidents", "investigating", "", "Warning", "sap-icon://shield"),
    Attention("rulesInTesting", "correlation-rules", "testing", "", "Information", "sap-icon://lab"),
    Attention("expiringIndicators", "threat-indicators", "active", "", "Information", "sap-icon://past"),
];

/// Security operations overview: tile KPIs, situations that need attention, SOC metrics (MTTA, MTTR, false
/// positive rate, SLA compliance), open alerts by severity, the event trend of the last 24 hours, the riskiest
/// open alerts, active incidents by SLA, top talkers and MITRE tactics.
class OverviewUseCase {
    private KpiSource[] tiles;
    private SecuritySources src;
    private IClock clock;

    this(KpiSource[] tiles, SecuritySources src, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        immutable nowIso = clock.nowIso();
        immutable nowUnix = clock.nowUnix();
        immutable dayAgo = nowUnix - 86_400;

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

        auto alerts = src.alerts.findAll(tenant);
        auto incidents = src.incidents.findAll(tenant);
        auto events = src.events.findAll(tenant);
        auto rules = src.rules.findAll(tenant);
        auto indicators = src.indicators.findAll(tenant);
        auto open = alerts.filter!(a => DetectionEngine.isOpen(a.status)).array;
        auto active = incidents.filter!(i => DetectionEngine.isActive(i.status)).array;

        auto attention = Json.emptyObject;
        attention["criticalAlerts"] = cast(long) open.count!(a => a.severity == Severity.critical);
        attention["slaBreachedIncidents"] = cast(long) active.count!(i => i.slaBreached);
        attention["unassignedAlerts"] = cast(long) open.count!(a => a.status == AlertStatus.open && !a.assignedTo.length);
        attention["highAlerts"] = cast(long) open.count!(a => a.severity == Severity.high);
        attention["activeIncidents"] = cast(long) active.length;
        attention["rulesInTesting"] = cast(long) rules.count!(r => r.status == RuleStatus.testing);
        attention["expiringIndicators"] = cast(long) indicators.count!((ref i) {
            if (i.status != IndicatorStatus.active || !i.validUntil.length) return false;
            immutable until = isoToUnix(i.validUntil);
            return until != long.min && until - nowUnix <= 7 * 86_400;
        });

        // SOC metrics.
        auto metrics = Json.emptyObject;
        long ackSum, ackN, fixSum, fixN, fp, resolved, slaN, slaOk;
        foreach (ref a; alerts) {
            if (a.acknowledgedAt.length) {
                immutable d = isoToUnix(a.acknowledgedAt) - isoToUnix(a.createdAt);
                if (d >= 0) { ackSum += d; ackN++; }
            }
            if (a.status == AlertStatus.falsePositive) fp++;
            if (a.status == AlertStatus.resolved) resolved++;
        }
        foreach (ref i; incidents) {
            if (i.status != IncidentStatus.closed || !i.closedAt.length) continue;
            immutable d = isoToUnix(i.closedAt) - isoToUnix(i.detectedAt);
            if (d >= 0) { fixSum += d; fixN++; }
            if (i.slaDueAt.length) {
                slaN++;
                if (i.closedAt <= i.slaDueAt) slaOk++;
            }
        }
        long eventsDay, alertsDay;
        foreach (ref e; events) if (isoToUnix(e.timestamp) >= dayAgo) eventsDay++;
        foreach (ref a; alerts) if (isoToUnix(a.createdAt) >= dayAgo) alertsDay++;
        metrics["eventsLast24h"] = eventsDay;
        metrics["alertsLast24h"] = alertsDay;
        metrics["openAlerts"] = cast(long) open.length;
        metrics["activeIncidents"] = cast(long) active.length;
        metrics["mttaMinutes"] = ackN ? cast(double) ackSum / ackN / 60.0 : 0.0;
        metrics["mttrHours"] = fixN ? cast(double) fixSum / fixN / 3600.0 : 0.0;
        metrics["falsePositiveRate"] = fp + resolved ? 100.0 * fp / (fp + resolved) : 0.0;
        metrics["slaCompliance"] = slaN ? 100.0 * slaOk / slaN : 100.0;
        metrics["rulesEnabled"] = cast(long) rules.count!(r => r.status == RuleStatus.enabled);
        metrics["indicatorsActive"] = cast(long) indicators.count!(i => i.status == IndicatorStatus.active);
        metrics["assetsMonitored"] = cast(long) src.assets.findAll(tenant).count!(a => a.status != AssetStatus.decommissioned);

        // Open alerts by severity (most severe first).
        auto bySeverity = Json.emptyArray;
        foreach_reverse (s; EnumMembers!Severity) {
            auto j = Json.emptyObject;
            j["severity"] = s.to!string;
            j["count"] = cast(long) open.count!(a => a.severity == s);
            bySeverity ~= j;
        }

        // Events and alerts per hour of the last 24 hours.
        long[24] eventBuckets, alertBuckets;
        immutable start = (nowUnix / 3600 - 23) * 3600;
        foreach (ref e; events) {
            immutable t = isoToUnix(e.timestamp);
            if (t >= start && t < start + 24 * 3600) eventBuckets[(t - start) / 3600]++;
        }
        foreach (ref a; alerts) {
            immutable t = isoToUnix(a.createdAt);
            if (t >= start && t < start + 24 * 3600) alertBuckets[(t - start) / 3600]++;
        }
        auto trend = Json.emptyArray;
        foreach (h; 0 .. 24) {
            auto j = Json.emptyObject;
            j["hour"] = clock.iso(start + h * 3600L);
            j["events"] = eventBuckets[h];
            j["alerts"] = alertBuckets[h];
            trend ~= j;
        }

        // Riskiest open alerts.
        auto ranked = open.dup;
        ranked.sort!((a, b) => a.riskScore != b.riskScore ? a.riskScore > b.riskScore : a.lastSeenAt > b.lastSeenAt);
        auto topAlerts = Json.emptyArray;
        foreach (ref a; ranked.length > 6 ? ranked[0 .. 6] : ranked) {
            auto j = Json.emptyObject;
            j["id"] = a.id;
            j["alertNumber"] = a.alertNumber;
            j["title"] = a.title;
            j["severity"] = a.severity.to!string;
            j["riskScore"] = a.riskScore;
            j["status"] = a.status.to!string;
            j["assignedTo"] = a.assignedTo;
            j["eventCount"] = a.eventCount;
            j["lastSeenAt"] = a.lastSeenAt;
            topAlerts ~= j;
        }

        // Active incidents by SLA due date.
        active.sort!((a, b) => a.slaDueAt < b.slaDueAt);
        auto incidentList = Json.emptyArray;
        foreach (ref i; active.length > 6 ? active[0 .. 6] : active) {
            auto j = Json.emptyObject;
            j["id"] = i.id;
            j["incidentNumber"] = i.incidentNumber;
            j["title"] = i.title;
            j["severity"] = i.severity.to!string;
            j["status"] = i.status.to!string;
            j["leadAnalyst"] = i.leadAnalyst;
            j["slaDueAt"] = i.slaDueAt;
            j["slaBreached"] = i.slaBreached;
            j["alertCount"] = i.alertCount;
            incidentList ~= j;
        }

        // Top source addresses of the last 24 hours and MITRE tactics of the open alerts.
        long[string] talkers, tactics;
        foreach (ref e; events)
            if (e.sourceIp.length && isoToUnix(e.timestamp) >= dayAgo) talkers[e.sourceIp]++;
        foreach (ref a; open)
            if (a.mitreTactic.length) tactics[a.mitreTactic]++;

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;          // name kept for the launchpad / web UI ("needs attention")
        j["metrics"] = metrics;
        j["severity"] = bySeverity;
        j["trend"] = trend;
        j["topAlerts"] = topAlerts;
        j["incidents"] = incidentList;
        j["topSources"] = ranking(talkers, "sourceIp", 5);
        j["tactics"] = ranking(tactics, "tactic", 5);
        j["generatedAt"] = nowIso;
        return j;
    }

    /// Situations with a count (informational ones left out), most severe first: attention part of the
    /// notification center.
    Json attention(const ref Principal actor) {
        auto counts = overview(actor)["alerts"];
        auto items = Json.emptyArray;
        long total;
        foreach (a; attentionCatalog) {
            immutable n = counts[a.key].get!long;
            if (n <= 0 || a.severity == "Information") continue;
            auto j = Json.emptyObject;
            j["key"] = a.key;
            j["count"] = n;
            j["severity"] = a.severity;
            j["icon"] = a.icon;
            j["entitySet"] = a.entitySet;
            j["status"] = a.status;
            j["filter"] = a.filter;
            items ~= j;
            total += n;
        }
        auto j = Json.emptyObject;
        j["total"] = total;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    private static Json ranking(long[string] counts, string keyName, size_t top) @trusted {
        auto keys = counts.keys;
        keys.sort!((a, b) => counts[a] != counts[b] ? counts[a] > counts[b] : a < b);
        auto arr = Json.emptyArray;
        foreach (k; keys.length > top ? keys[0 .. top] : keys) {
            auto j = Json.emptyObject;
            j[keyName] = k;
            j["count"] = counts[k];
            arr ~= j;
        }
        return arr;
    }
}
