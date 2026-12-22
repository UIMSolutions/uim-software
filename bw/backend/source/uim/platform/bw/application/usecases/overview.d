/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.bw.application.services;
import uim.platform.bw.application.usecases.warehouse_operations;
import uim.platform.bw.domain;
import uim.platform.bw.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// A situation that needs attention: launchpad "needs attention" card, the attention section of the
/// notification center and the attention cards of the web UI. `entitySet`, `status` and `filter` (field=value)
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
    Attention("failedChains", "process-chains", "", "lastRunStatus=failed", "Error", "sap-icon://error"),
    Attention("failedLoads", "data-transfer-processes", "", "lastRunStatus=failed", "Error", "sap-icon://alert"),
    Attention("expiringAuthorizations", "analysis-authorizations", "active", "", "Warning", "sap-icon://past"),
    Attention("chainsNeverRun", "process-chains", "active", "lastRunStatus=never", "Warning", "sap-icon://pending"),
    Attention("draftInfoObjects", "info-objects", "draft", "", "Information", "sap-icon://dimension"),
    Attention("revisedProviders", "composite-providers", "revised", "", "Information", "sap-icon://combine"),
    Attention("lockedDataSlices", "planning-objects", "", "locked=true", "Information", "sap-icon://locked"),
];

/// Warehouse overview: tile KPIs, situations that need attention, operational metrics (runs, success rate,
/// load volume, query executions), object versions, the run trend of the last 24 hours, the latest chain runs,
/// the next scheduled runs, source systems and the most used queries.
class OverviewUseCase {
    private KpiSource[] tiles;
    private WarehouseSources src;
    private IClock clock;

    this(KpiSource[] tiles, WarehouseSources src, IClock clock) {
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
        long[string] byStatus;
        long objects;
        foreach (t; tiles) {
            auto counts = t.statusCounts(actor);
            long total;
            auto statuses = Json.emptyObject;
            foreach (status, n; counts) {
                total += n;
                statuses[status] = cast(long) n;
            }
            if (t.entitySet != RunLog.entitySet) {
                objects += total;
                foreach (status, n; counts) byStatus[status] += n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = statuses;
            tileArr ~= tile;
        }

        auto chains = src.chains.findAll(tenant);
        auto runs = src.runs.findAll(tenant);
        auto dtps = src.dtps.findAll(tenant);
        auto auths = src.authorizations.findAll(tenant);
        auto queries = src.queries.findAll(tenant);
        auto sources = src.dataSources.findAll(tenant);

        auto attention = Json.emptyObject;
        attention["failedChains"] = cast(long) chains.count!(c => c.lastRunStatus == RunStatus.failed);
        attention["failedLoads"] = cast(long) dtps.count!(d => d.lastRunStatus == RunStatus.failed);
        attention["expiringAuthorizations"] = cast(long) auths.count!((ref a) {
            if (a.status != ObjectStatus.active || !a.validTo.length) return false;
            immutable until = isoToUnix(a.validTo ~ "T23:59:59Z");
            return until != long.min && until - nowUnix <= 14 * 86_400;
        });
        attention["chainsNeverRun"] = cast(long) chains.count!(c => StatusPolicy.isUsable(c.status) && c.lastRunStatus == RunStatus.never);
        attention["draftInfoObjects"] = statusCount(tileArr, InfoObject.entitySet, "draft");
        attention["revisedProviders"] = statusCount(tileArr, CompositeProvider.entitySet, "revised");
        attention["lockedDataSlices"] = cast(long) src.planning.findAll(tenant).count!(p => p.locked);

        // Operational metrics of the last 24 hours.
        long chainRuns, chainOk, chainMs, records, queryRuns, failedRuns;
        foreach (ref r; runs) {
            immutable at = isoToUnix(r.startedAt);
            if (at < dayAgo || !StatusPolicy.isTerminal(r.status)) continue;
            if (r.status == RunStatus.failed) failedRuns++;
            final switch (r.runType) {
            case RunType.processChain:
                chainRuns++;
                chainMs += r.durationMs;
                if (r.status == RunStatus.succeeded) chainOk++;
                break;
            case RunType.dataTransfer:
                if (r.status == RunStatus.succeeded) records += r.records;
                break;
            case RunType.queryExecution:
                queryRuns++;
                break;
            }
        }
        string[] systems;
        foreach (ref s; sources)
            if (s.sourceSystem.length && !canFindStr(systems, s.sourceSystem)) systems ~= s.sourceSystem;

        auto metrics = Json.emptyObject;
        metrics["objects"] = objects;
        metrics["activeObjects"] = byStatus.get("active", 0) + byStatus.get("revised", 0);
        metrics["activeShare"] = objects ? 100.0 * (byStatus.get("active", 0) + byStatus.get("revised", 0)) / objects : 0.0;
        metrics["chainRunsLast24h"] = chainRuns;
        metrics["successRate"] = chainRuns ? 100.0 * chainOk / chainRuns : 100.0;
        metrics["recordsLast24h"] = records;
        metrics["avgChainSeconds"] = chainRuns ? cast(double) chainMs / chainRuns / 1000.0 : 0.0;
        metrics["queriesLast24h"] = queryRuns;
        metrics["failedRunsLast24h"] = failedRuns;
        metrics["chainsScheduled"] = cast(long) chains.count!(c => StatusPolicy.isUsable(c.status) && c.schedule != ScheduleType.manual);
        metrics["sourceSystems"] = cast(long) systems.length;
        metrics["apisPublished"] = cast(long) src.apis.findAll(tenant).count!(a => StatusPolicy.isUsable(a.status));

        // Object versions over all warehouse objects.
        auto versions = Json.emptyArray;
        foreach (s; EnumMembers!ObjectStatus) {
            auto j = Json.emptyObject;
            j["status"] = s.to!string;
            j["count"] = byStatus.get(s.to!string, 0);
            versions ~= j;
        }

        // Loads, failures and query executions per hour of the last 24 hours.
        long[24] loads, failures, executions;
        immutable start = (nowUnix / 3600 - 23) * 3600;
        foreach (ref r; runs) {
            immutable t = isoToUnix(r.startedAt);
            if (t < start || t >= start + 24 * 3600) continue;
            immutable h = (t - start) / 3600;
            if (r.status == RunStatus.failed) failures[h]++;
            else if (r.runType == RunType.dataTransfer) loads[h]++;
            else if (r.runType == RunType.queryExecution) executions[h]++;
        }
        auto trend = Json.emptyArray;
        foreach (h; 0 .. 24) {
            auto j = Json.emptyObject;
            j["hour"] = clock.iso(start + h * 3600L);
            j["loads"] = loads[h];
            j["failures"] = failures[h];
            j["queries"] = executions[h];
            trend ~= j;
        }

        // Latest chain runs.
        auto chainLog = runs.filter!(r => r.runType == RunType.processChain).array;
        chainLog.sort!((a, b) => a.startedAt != b.startedAt ? a.startedAt > b.startedAt : a.runNumber > b.runNumber);
        auto recent = Json.emptyArray;
        foreach (ref r; chainLog.length > 6 ? chainLog[0 .. 6] : chainLog) {
            auto j = Json.emptyObject;
            j["id"] = r.id;
            j["runNumber"] = r.runNumber;
            j["objectId"] = r.objectId;
            j["objectName"] = r.objectName;
            j["status"] = r.status.to!string;
            j["records"] = r.records;
            j["durationMs"] = r.durationMs;
            j["startedAt"] = r.startedAt;
            j["message"] = r.message;
            recent ~= j;
        }

        // Next scheduled runs.
        auto scheduled = chains.filter!(c => c.nextRunAt.length > 0).array;
        scheduled.sort!((a, b) => a.nextRunAt < b.nextRunAt);
        auto next = Json.emptyArray;
        foreach (ref c; scheduled.length > 6 ? scheduled[0 .. 6] : scheduled) {
            auto j = Json.emptyObject;
            j["id"] = c.id;
            j["technicalName"] = c.technicalName;
            j["name"] = c.name;
            j["schedule"] = c.schedule.to!string;
            j["nextRunAt"] = c.nextRunAt;
            j["lastRunStatus"] = c.lastRunStatus.to!string;
            next ~= j;
        }

        long[string] perSystem, perQuery;
        foreach (ref s; sources)
            if (s.sourceSystem.length) perSystem[s.sourceSystem]++;
        foreach (ref q; queries)
            if (q.executionCount > 0) perQuery[q.technicalName] = q.executionCount;

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["attention"] = attention;
        j["metrics"] = metrics;
        j["versions"] = versions;
        j["trend"] = trend;
        j["recentRuns"] = recent;
        j["nextRuns"] = next;
        j["sourceSystems"] = ranking(perSystem, "sourceSystem", 5);
        j["topQueries"] = ranking(perQuery, "query", 5);
        j["generatedAt"] = nowIso;
        return j;
    }

    /// Situations with a count (informational ones left out), most severe first: attention part of the
    /// notification center.
    Json attention(const ref Principal actor) {
        auto counts = overview(actor)["attention"];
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

    private static long statusCount(Json tiles, string entitySet, string status) @trusted {
        foreach (t; tiles.byValue)
            if (t["entitySet"].get!string == entitySet) {
                auto p = status in t["byStatus"];
                return p is null ? 0 : p.get!long;
            }
        return 0;
    }

    private static bool canFindStr(const string[] list, string value) {
        foreach (s; list) if (s == value) return true;
        return false;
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
