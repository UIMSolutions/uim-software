/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.application.usecases.release_readiness;

import std.algorithm.searching : canFind;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.alm.application.services;
import uim.platform.alm.domain;
import uim.platform.alm.ports;

@safe:

/// Release quality gate and deployment gate (cross-aggregate rules of the release process).
///
/// Relevant for a release are the test cases of all test plans assigned to it, and the defects of its
/// solution that are linked to one of these test cases or to no test case at all (operations defects).
class ReleaseReadinessUseCase {
    private IRepository!Release releases;
    private IRepository!TestPlan plans;
    private IRepository!TestCase cases;
    private IRepository!Defect defects;
    private IRepository!Environment environments;
    private QualityGate gate;

    this(IRepository!Release releases, IRepository!TestPlan plans, IRepository!TestCase cases,
        IRepository!Defect defects, IRepository!Environment environments, QualityGate gate) {
        this.releases = releases;
        this.plans = plans;
        this.cases = cases;
        this.defects = defects;
        this.environments = environments;
        this.gate = gate;
    }

    /// Readiness of a release (GET /api/v1/alm/releases/:id/readiness).
    ReleaseReadiness readiness(const ref Principal actor, string releaseId) {
        requireScope(actor, Scope.Display);
        Release release;
        if (!releases.tryFind(actor.tenantId, releaseId, release))
            throw new NotFoundException(Release.entitySet, releaseId);
        return evaluate(release);
    }

    ReleaseReadiness evaluate(const ref Release release) {
        string[] planIds;
        foreach (p; plans.findAll(release.tenantId))
            if (p.releaseId == release.id) planIds ~= p.id;

        TestCase[] relevantCases;
        string[] caseIds;
        foreach (c; cases.findAll(release.tenantId))
            if (planIds.canFind(c.planId)) {
                relevantCases ~= c;
                caseIds ~= c.id;
            }

        Defect[] relevantDefects;
        foreach (d; defects.findAll(release.tenantId))
            if (d.solutionId == release.solutionId && (d.testCaseId.length == 0 || caseIds.canFind(d.testCaseId)))
                relevantDefects ~= d;
        return gate.evaluate(relevantCases, relevantDefects);
    }

    /// Rule for releases: approval requires a passed quality gate.
    void releaseRule(const ref Principal actor, const ref Release before, const ref Release after) {
        if (after.status != ReleaseStatus.approved || before.status == ReleaseStatus.approved)
            return;
        auto r = evaluate(after);
        if (r.ready)
            return;
        FieldError[] details;
        foreach (b; r.blockers)
            details ~= FieldError("status", b, [r.failed.to!string, (cast(long) r.passRate).to!string,
                (cast(long) gate.minPassRate).to!string, r.blockingDefects.to!string]);
        throw new AlmException(ErrorKind.conflict, "error.qualityGate", [after.releaseVersion], details);
    }

    /// Rule for deployments: a rollout may only start for a releasable release on a usable environment;
    /// production requires an approved release.
    void deploymentRule(const ref Principal actor, const ref Deployment before, const ref Deployment after) {
        immutable starting = (after.status == DeploymentStatus.running || after.status == DeploymentStatus.succeeded)
            && after.status != before.status;
        if (!starting)
            return;
        Release release;
        Environment env;
        if (!releases.tryFind(after.tenantId, after.releaseId, release))
            throw new NotFoundException(Release.entitySet, after.releaseId);
        if (!environments.tryFind(after.tenantId, after.environmentId, env))
            throw new NotFoundException(Environment.entitySet, after.environmentId);

        with (ReleaseStatus)
            if ([draft, rolledBack, archived].canFind(release.status))
                throw new ConflictException("error.deploymentGate.release", [release.releaseVersion, release.status.to!string]);
        if (env.environmentType == EnvironmentType.prod
                && release.status != ReleaseStatus.approved && release.status != ReleaseStatus.deployed)
            throw new ConflictException("error.deploymentGate.production", [release.releaseVersion]);
        if (env.status == EnvironmentStatus.down || env.status == EnvironmentStatus.decommissioned)
            throw new ConflictException("error.deploymentGate.environment", [env.name, env.status.to!string]);
    }
}

/// JSON view of a readiness evaluation.
Json readinessView(const ReleaseReadiness r) {
    auto j = Json.emptyObject;
    j["testCases"] = r.testCases;
    j["passed"] = r.passed;
    j["failed"] = r.failed;
    j["notExecuted"] = r.notExecuted;
    j["blockingDefects"] = r.blockingDefects;
    j["passRate"] = r.passRate;
    j["ready"] = r.ready;
    auto blockers = Json.emptyArray;
    foreach (b; r.blockers) blockers ~= Json(b);
    j["blockers"] = blockers;
    return j;
}
