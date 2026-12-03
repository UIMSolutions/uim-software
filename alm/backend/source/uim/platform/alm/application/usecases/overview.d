/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.alm.application.services;
import uim.platform.alm.application.usecases.release_readiness;
import uim.platform.alm.domain;
import uim.platform.alm.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// Repositories the overview reads from.
struct OverviewSources {
    IRepository!Task tasks;
    IRepository!Defect defects;
    IRepository!Alert alerts;
    IRepository!Deployment deployments;
    IRepository!Environment environments;
    IRepository!Release releases;
    IRepository!TestCase testCases;
}

/// Launchpad overview (portfolio summary): tile KPIs, attention items, test quality and the
/// readiness of the upcoming releases.
class OverviewUseCase {
    private KpiSource[] tiles;
    private OverviewSources src;
    private ReleaseReadinessUseCase readiness;
    private IClock clock;

    this(KpiSource[] tiles, OverviewSources src, ReleaseReadinessUseCase readiness, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.readiness = readiness;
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

        immutable today = clock.nowIso()[0 .. 10];
        auto tasks = src.tasks.findAll(tenant);
        auto attention = Json.emptyObject;
        attention["criticalAlerts"] = cast(long) src.alerts.findAll(tenant).count!(a =>
            (a.severity == Severity.high || a.severity == Severity.critical)
            && (a.status == AlertStatus.open || a.status == AlertStatus.acknowledged));
        attention["blockingDefects"] = cast(long) src.defects.findAll(tenant).count!(d => QualityGate.isBlocking(d));
        attention["blockedTasks"] = cast(long) tasks.count!(t => t.status == TaskStatus.blocked);
        attention["overdueTasks"] = cast(long) tasks.count!(t => t.dueDate.length && t.dueDate < today
            && t.status != TaskStatus.done && t.status != TaskStatus.cancelled);
        attention["failedDeployments"] = cast(long) src.deployments.findAll(tenant)
            .count!(d => d.status == DeploymentStatus.failed);
        attention["environmentsDown"] = cast(long) src.environments.findAll(tenant)
            .count!(e => e.status == EnvironmentStatus.down || e.status == EnvironmentStatus.degraded);

        auto quality = Json.emptyObject;
        long executed, passed, failed, relevant;
        foreach (c; src.testCases.findAll(tenant)) {
            if (c.status == TestCaseStatus.obsolete) continue;
            relevant++;
            if (c.status == TestCaseStatus.passed) passed++;
            if (c.status == TestCaseStatus.failed) failed++;
        }
        executed = passed + failed;
        quality["testCases"] = relevant;
        quality["executed"] = executed;
        quality["passed"] = passed;
        quality["failed"] = failed;
        quality["passRate"] = relevant ? 100.0 * passed / relevant : 0.0;

        auto upcoming = src.releases.findAll(tenant)
            .filter!(r => r.status == ReleaseStatus.planned || r.status == ReleaseStatus.inTest
                || r.status == ReleaseStatus.approved)
            .array;
        upcoming.sort!((a, b) => (a.plannedGoLive.length ? a.plannedGoLive : "9999") < (b.plannedGoLive.length ? b.plannedGoLive : "9999"));
        auto releaseArr = Json.emptyArray;
        foreach (r; upcoming.length > 5 ? upcoming[0 .. 5] : upcoming) {
            auto j = Json.emptyObject;
            j["id"] = r.id;
            j["name"] = r.name;
            j["releaseVersion"] = r.releaseVersion;
            j["status"] = r.status.to!string;
            j["plannedGoLive"] = r.plannedGoLive;
            j["readiness"] = readinessView(readiness.evaluate(r));
            releaseArr ~= j;
        }

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;
        j["quality"] = quality;
        j["releases"] = releaseArr;
        j["generatedAt"] = clock.nowIso();
        return j;
    }
}
