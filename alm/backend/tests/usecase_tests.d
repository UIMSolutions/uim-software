/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, lifecycle rules, release quality gate, deployment gate, follow-up events,
/// authentication lockout and IAM guards.
module usecase_tests;

import vibe.data.json : Json, parseJsonString;
import uim.platform.alm;

private Container testContainer() {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.demoPassword = "DemoUser12345";
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    config.seedDemoData = false;
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    return c;
}

private Principal login(Container c, string user, string password) {
    return c.authentication.login(user, password).principal;
}

private bool throws(E)(scope void delegate() dg) {
    try dg();
    catch (E) return true;
    return false;
}

private Json j(string text) {
    return parseJsonString(text);
}

// CRUD, authorization, validation, references, tenant isolation, lifecycle
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto contributor = login(c, "contributor", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto solutions = c.useCase!Solution;

    // create + generated key + audit trail
    auto s = solutions.create(contributor, j(`{"code":"S4-FIN","name":"Finance Transformation","owner":"Clara"}`));
    assert(s.id.length && s.id[0 .. 4] == "SOL-");
    assert(s.tenantId == defaultTenant && s.createdBy == "contributor");
    assert(s.status == SolutionStage.explore);

    // viewers can read but not write
    assert(solutions.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { solutions.create(viewer, j(`{"code":"X","name":"Y"}`)); }));

    // validation returns all field errors
    try {
        c.useCase!Project.create(contributor, j(`{"plannedStart":"2026-05-02","plannedEnd":"2026-05-01","currency":"eur"}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 4); // name, solutionId, plannedEnd, currency
    }

    // solution stages advance one step at a time
    assert(throws!ConflictException(() { solutions.update(contributor, s.id, j(`{"status":"run"}`)); }));
    assert(solutions.update(contributor, s.id, j(`{"status":"design"}`)).status == SolutionStage.design);

    // search, filter, paging
    solutions.create(contributor, j(`{"code":"CX","name":"Customer Portal","owner":"Jonas"}`));
    ListQuery q;
    q.search = "portal";
    assert(solutions.list(contributor, q).total == 1);
    q = ListQuery.init;
    q.filters["owner"] = "Clara";
    assert(solutions.list(contributor, q).items[0].code == "S4-FIN");
    q = ListQuery.init;
    q.top = 1;
    auto page = solutions.list(contributor, q);
    assert(page.items.length == 1 && page.total == 2);

    // references must exist in the same tenant
    auto projects = c.useCase!Project;
    assert(throws!ValidationException(() {
        projects.create(contributor, j(`{"name":"Wave 1","solutionId":"SOL-NOPE"}`));
    }));
    auto p = projects.create(contributor, Json(["name": Json("Wave 1"), "solutionId": Json(s.id)]));
    assert(p.solutionId == s.id);

    // tasks: terminal state, self dependency
    auto tasks = c.useCase!Task;
    auto t = tasks.create(contributor, Json(["title": Json("Migrate"), "projectId": Json(p.id)]));
    assert(throws!ValidationException(() { tasks.update(contributor, t.id, Json(["dependencyTaskId": Json(t.id)])); }));
    tasks.update(contributor, t.id, j(`{"status":"cancelled"}`));
    assert(throws!ConflictException(() { tasks.update(contributor, t.id, j(`{"status":"inProgress"}`)); }));

    // tenant isolation
    Principal foreign = contributor;
    foreign.tenantId = "other";
    assert(solutions.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { solutions.get(foreign, s.id); }));

    // duplicate client keys are rejected
    solutions.create(contributor, j(`{"id":"SOL-MIGRATED","code":"M","name":"Migrated"}`));
    assert(throws!ConflictException(() {
        solutions.create(contributor, j(`{"id":"SOL-MIGRATED","code":"N","name":"Again"}`));
    }));

    // overview KPIs
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "solutions");
    assert(overview["tiles"][0]["total"].get!long == 3);
    assert(admin.has(Scope.Admin));
}

// Release quality gate, deployment gate and follow-up events
unittest {
    auto c = testContainer();
    auto contributor = login(c, "contributor", "DemoUser12345");
    auto rm = login(c, "releasemanager", "DemoUser12345");

    auto sol = c.useCase!Solution.create(contributor, j(`{"code":"CX","name":"Portal"}`));
    auto release = c.useCase!Release.create(contributor, Json(["releaseVersion": Json("1.0"), "name": Json("MVP"),
        "solutionId": Json(sol.id), "status": Json("inTest")]));
    auto prod = c.useCase!Environment.create(contributor, j(`{"name":"PROD","environmentType":"prod"}`));
    auto qa = c.useCase!Environment.create(contributor, j(`{"name":"QA","environmentType":"qa"}`));
    auto releases = c.useCase!Release;

    // contributors cannot approve; without tests the gate blocks even a release manager
    assert(throws!AccessDeniedException(() { releases.update(contributor, release.id, j(`{"status":"approved"}`)); }));
    try {
        releases.update(rm, release.id, j(`{"status":"approved"}`));
        assert(false);
    } catch (AlmException e) {
        assert(e.kind == ErrorKind.conflict && e.messageKey == "error.qualityGate");
        assert(e.fieldErrors[0].messageKey == "gate.noTests");
    }

    // test plan + cases + blocking defect
    auto plan = c.useCase!TestPlan.create(contributor, Json(["name": Json("Acceptance"), "solutionId": Json(sol.id),
        "releaseId": Json(release.id)]));
    auto tc1 = c.useCase!TestCase.create(contributor, Json(["name": Json("Login"), "planId": Json(plan.id)]));
    auto tc2 = c.useCase!TestCase.create(contributor, Json(["name": Json("Order"), "planId": Json(plan.id)]));
    auto executed = c.useCase!TestCase.update(contributor, tc1.id, j(`{"status":"passed"}`));
    assert(executed.executedBy == "contributor" && executed.executedAt.length == 10);
    c.useCase!TestCase.update(contributor, tc2.id, j(`{"status":"failed"}`));
    auto defect = c.useCase!Defect.create(contributor, Json(["title": Json("Order fails"), "solutionId": Json(sol.id),
        "testCaseId": Json(tc2.id), "severity": Json("critical")]));

    auto r = c.releaseReadiness.readiness(rm, release.id);
    assert(!r.ready && r.failed == 1 && r.blockingDefects == 1 && r.passRate == 50);

    // a not yet approved release cannot go to production, but to QA
    auto deployments = c.useCase!Deployment;
    auto toProd = deployments.create(contributor, Json(["releaseId": Json(release.id), "environmentId": Json(prod.id)]));
    assert(throws!ConflictException(() { deployments.update(contributor, toProd.id, j(`{"status":"running"}`)); }));
    auto toQa = deployments.create(contributor, Json(["releaseId": Json(release.id), "environmentId": Json(qa.id)]));
    auto running = deployments.update(contributor, toQa.id, j(`{"status":"running"}`));
    assert(running.startedAt.length && running.executedBy == "contributor");
    assert(throws!ConflictException(() { deployments.update(contributor, toQa.id, j(`{"status":"scheduled"}`)); }));

    // fix: re-test, close the defect → the gate opens and records the approver
    c.useCase!TestCase.update(contributor, tc2.id, j(`{"status":"passed"}`));
    c.useCase!Defect.update(contributor, defect.id, j(`{"status":"fixed"}`));
    assert(c.releaseReadiness.readiness(rm, release.id).ready);
    auto approved = releases.update(rm, release.id, j(`{"status":"approved"}`));
    assert(approved.status == ReleaseStatus.approved && approved.approvedBy == "releasemanager");

    // production rollout; success marks the release as deployed (event handler)
    deployments.update(contributor, toProd.id, j(`{"status":"running"}`));
    auto done = deployments.update(contributor, toProd.id, j(`{"status":"succeeded"}`));
    assert(done.finishedAt.length);
    auto shipped = releases.get(rm, release.id);
    assert(shipped.status == ReleaseStatus.deployed && shipped.actualGoLive.length == 10);

    // only approvers may revert a deployment
    assert(throws!AccessDeniedException(() { deployments.update(contributor, toProd.id, j(`{"status":"reverted"}`)); }));
    assert(deployments.update(rm, toProd.id, j(`{"status":"reverted"}`)).status == DeploymentStatus.reverted);

    // alerts are stamped on acknowledge / resolve
    auto alert = c.useCase!Alert.create(contributor, j(`{"summary":"Queue backlog","severity":"critical"}`));
    assert(alert.raisedAt.length);
    assert(c.useCase!Alert.update(contributor, alert.id, j(`{"status":"acknowledged"}`)).acknowledgedBy == "contributor");
    assert(c.useCase!Alert.update(contributor, alert.id, j(`{"status":"resolved"}`)).resolvedAt.length);

    // overview reflects attention items and quality
    auto o = c.overview.overview(rm);
    assert(o["quality"]["passRate"].get!double == 100);
    assert(o["alerts"]["criticalAlerts"].get!long == 0);
}

// Authentication, lockout, token revocation, IAM guards
unittest {
    auto c = testContainer();

    // wrong passwords lock the account after maxFailedLogins attempts
    foreach (i; 0 .. 5)
        assert(throws!AuthenticationException(() { c.authentication.login("viewer", "wrong-password"); }));
    assert(throws!AccountLockedException(() { c.authentication.login("viewer", "DemoUser12345"); }));
    assert(throws!AuthenticationException(() { c.authentication.login("nobody", "whatever"); }));

    // admin unlocks; token round trip and logout revocation
    auto admin = login(c, "admin", "Bootstrap12345");
    User viewer;
    assert(c.users.tryFindByUsername("viewer", viewer));
    c.iam.update(admin, viewer.id, j(`{"unlock":true}`));
    auto result = c.authentication.login("viewer", "DemoUser12345");
    auto principal = c.tokens.verify(result.token.token);
    assert(principal.username == "viewer" && principal.has(Scope.Display) && !principal.has(Scope.Edit));
    c.authentication.logout(principal);
    assert(throws!AuthenticationException(() { c.tokens.verify(result.token.token); }));

    // IAM guards: password policy, unique usernames, known roles, no self-lockout, last admin
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"weak","password":"short","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"contributor","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Planner"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, j(`{"username":"ops","password":"Operator12345","roles":["Contributor","ReleaseManager"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    assert(opsPrincipal.has(Scope.Approve) && !opsPrincipal.has(Scope.Admin));
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["Contributor", "ReleaseManager"]);
}

// Demo seed data loads and is consistent (all references resolve)
unittest {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    seedDemoData(c, "data/seed/demo.json");
    auto admin = login(c, "admin", "Bootstrap12345");
    assert(c.useCase!Solution.list(admin, ListQuery.init).total == 4);

    static foreach (T; BusinessEntities) {{
        auto uc = c.useCase!T;
        foreach (item; uc.list(admin, ListQuery.init).items) {
            auto errors = validateEntity(item);
            assert(errors.length == 0, T.stringof ~ " " ~ item.id ~ " invalid");
            // re-saving every object passes the reference checks
            uc.update(admin, item.id, Json.emptyObject);
        }
    }}

    auto o = c.overview.overview(admin);
    assert(o["alerts"]["criticalAlerts"].get!long == 1);
    assert(o["alerts"]["blockedTasks"].get!long == 1);
    assert(o["releases"].length == 3);
    assert(!c.releaseReadiness.readiness(admin, "REL-0001").ready);
    assert(c.releaseReadiness.readiness(admin, "REL-0004").ready);
}
