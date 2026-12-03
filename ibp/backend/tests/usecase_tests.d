/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, lifecycle rules, S&OP consensus gate, supply sign-off gate, planning area lock,
/// follow-up events, authentication lockout and IAM guards.
module usecase_tests;

import vibe.data.json : Json, parseJsonString;
import uim.platform.ibp;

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
    auto planner = login(c, "planner", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto areas = c.useCase!PlanningArea;

    // create + generated key + audit trail + defaults
    auto a = areas.create(planner, j(`{"code":"EU","name":"Europe Consumer Products","owner":"Clara"}`));
    assert(a.id.length && a.id[0 .. 3] == "PA-");
    assert(a.tenantId == defaultTenant && a.createdBy == "planner");
    assert(a.status == PlanningAreaStatus.draft && a.timeBucket == TimeBucket.month && a.currency == "EUR");

    // viewers can read but not write
    assert(areas.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { areas.create(viewer, j(`{"code":"X","name":"Y"}`)); }));

    // validation returns all field errors
    try {
        c.useCase!DemandPlan.create(planner, j(`{"periodStart":"2026-05-02","periodEnd":"2026-05-01","forecastAccuracy":120}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 5); // name, planningAreaId, productId, periodEnd, forecastAccuracy
    }

    // search, filter, paging
    areas.update(planner, a.id, j(`{"status":"active"}`));
    areas.create(planner, j(`{"code":"NA","name":"North America","owner":"Jonas"}`));
    ListQuery q;
    q.search = "america";
    assert(areas.list(planner, q).total == 1);
    q = ListQuery.init;
    q.filters["owner"] = "Clara";
    assert(areas.list(planner, q).items[0].code == "EU");
    q = ListQuery.init;
    q.top = 1;
    auto page = areas.list(planner, q);
    assert(page.items.length == 1 && page.total == 2);

    // references must exist in the same tenant
    auto cycles = c.useCase!SopCycle;
    assert(throws!ValidationException(() {
        cycles.create(planner, j(`{"name":"Dec","planningAreaId":"PA-NOPE","cyclePeriod":"2026-12"}`));
    }));
    auto cycle = cycles.create(planner, Json(["name": Json("December"), "planningAreaId": Json(a.id),
        "cyclePeriod": Json("2026-12")]));
    assert(cycle.status == SopStep.productReview);

    // S&OP steps cannot be skipped, but may be sent back
    assert(throws!ConflictException(() { cycles.update(planner, cycle.id, j(`{"status":"supplyReview"}`)); }));
    cycles.update(planner, cycle.id, j(`{"status":"demandReview"}`));
    assert(cycles.update(planner, cycle.id, j(`{"status":"productReview"}`)).status == SopStep.productReview);

    // workspaces: decision required, terminal state
    auto ws = c.useCase!Workspace;
    auto w = ws.create(planner, Json(["title": Json("Capacity"), "planningAreaId": Json(a.id)]));
    assert(throws!ValidationException(() { ws.update(planner, w.id, j(`{"status":"closed"}`)); }));
    ws.update(planner, w.id, j(`{"status":"closed","decision":"Extra shift"}`));
    assert(throws!ConflictException(() { ws.update(planner, w.id, j(`{"status":"open"}`)); }));

    // tenant isolation
    Principal foreign = planner;
    foreign.tenantId = "other";
    assert(areas.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { areas.get(foreign, a.id); }));

    // duplicate client keys are rejected
    areas.create(planner, j(`{"id":"PA-MIGRATED","code":"M","name":"Migrated"}`));
    assert(throws!ConflictException(() {
        areas.create(planner, j(`{"id":"PA-MIGRATED","code":"N","name":"Again"}`));
    }));

    // a locked planning area freezes its plans
    auto locked = areas.create(planner, j(`{"code":"LCK","name":"Locked area","status":"locked"}`));
    assert(throws!ConflictException(() {
        c.useCase!DemandPlan.create(planner, Json(["name": Json("Frozen"), "planningAreaId": Json(locked.id),
            "productId": Json("FG-1")]));
    }));

    // overview KPIs
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "planning-areas");
    assert(overview["tiles"][0]["total"].get!long == 4);
    assert(admin.has(Scope.Admin));
}

// S&OP consensus gate, supply sign-off gate, order confirmation and follow-up events
unittest {
    auto c = testContainer();
    auto planner = login(c, "planner", "DemoUser12345");
    auto manager = login(c, "manager", "DemoUser12345");

    auto area = c.useCase!PlanningArea.create(planner, j(`{"code":"EU","name":"Europe","status":"active"}`));
    auto cycles = c.useCase!SopCycle;
    auto cycle = cycles.create(planner, Json(["name": Json("December"), "planningAreaId": Json(area.id),
        "cyclePeriod": Json("2026-12")]));
    foreach (step; ["demandReview", "supplyReview", "reconciliation", "executiveReview"])
        cycles.update(planner, cycle.id, Json(["status": Json(step)]));

    // planners cannot sign off; without demand the gate blocks even a planning manager
    assert(throws!AccessDeniedException(() { cycles.update(planner, cycle.id, j(`{"status":"closed"}`)); }));
    try {
        cycles.update(manager, cycle.id, j(`{"status":"closed"}`));
        assert(false);
    } catch (IbpException e) {
        assert(e.kind == ErrorKind.conflict && e.messageKey == "error.consensusGate");
        assert(e.fieldErrors[0].messageKey == "gate.noDemand");
    }

    // demand plan: approval needs the Approve scope and a consensus quantity
    auto demandUc = c.useCase!DemandPlan;
    auto demand = demandUc.create(planner, Json(["name": Json("Espresso DE"), "planningAreaId": Json(area.id),
        "sopCycleId": Json(cycle.id), "productId": Json("FG-1001")]));
    demandUc.update(planner, demand.id, j(`{"status":"inReview"}`));
    assert(throws!AccessDeniedException(() { demandUc.update(planner, demand.id, j(`{"status":"approved"}`)); }));
    assert(throws!ValidationException(() { demandUc.update(manager, demand.id, j(`{"status":"approved"}`)); }));
    demandUc.update(planner, demand.id, j(`{"consensusQuantity":1000}`));

    // supply plan cannot be signed off before its demand plan
    auto supplyUc = c.useCase!SupplyPlan;
    auto supply = supplyUc.create(planner, Json(["name": Json("Hamburg"), "planningAreaId": Json(area.id),
        "demandPlanId": Json(demand.id), "productId": Json("FG-1001"), "location": Json("Plant Hamburg"),
        "plannedQuantity": Json(900), "availableCapacity": Json(1000)]));
    supplyUc.update(planner, supply.id, j(`{"status":"inReview"}`));
    assert(throws!ConflictException(() { supplyUc.update(manager, supply.id, j(`{"status":"approved"}`)); }));

    auto approved = demandUc.update(manager, demand.id, j(`{"status":"approved"}`));
    assert(approved.approvedBy == "manager" && approved.approvedAt.length);
    supplyUc.update(manager, supply.id, j(`{"status":"approved"}`));

    // 90 % coverage and an open workspace still block the sign-off
    auto ws = c.useCase!Workspace.create(planner, Json(["title": Json("Shift"), "planningAreaId": Json(area.id),
        "sopCycleId": Json(cycle.id)]));
    auto r = c.sopReadiness.readiness(manager, cycle.id);
    assert(!r.ready && r.supplyCoverage == 90 && r.openWorkspaces == 1);
    assert(r.blockers == ["gate.supplyCoverage", "gate.openWorkspaces"]);

    // fix: more supply (overloaded → warning only), decide the workspace
    supplyUc.update(planner, supply.id, j(`{"plannedQuantity":1100}`));
    c.useCase!Workspace.update(planner, ws.id, j(`{"status":"agreed","decision":"Saturday shift"}`));
    r = c.sopReadiness.readiness(manager, cycle.id);
    assert(r.ready && r.supplyCoverage == 100 && r.warnings == ["gate.capacityOverloads"]);

    // sign-off releases the approved plans of the cycle (event handler) and stamps the cycle
    auto closed = cycles.update(manager, cycle.id, j(`{"status":"closed"}`));
    assert(closed.signedOffBy == "manager" && closed.signedOffAt.length);
    assert(demandUc.get(planner, demand.id).status == PlanStatus.released);
    assert(supplyUc.get(planner, supply.id).status == PlanStatus.released);
    assert(throws!ConflictException(() { cycles.update(manager, cycle.id, j(`{"status":"executiveReview"}`)); }));

    // response planning: confirmation must match the status and is stamped
    auto orders = c.useCase!ResponsePlan;
    auto order = orders.create(planner, Json(["orderNumber": Json("SO-1"), "planningAreaId": Json(area.id),
        "productId": Json("FG-1001"), "requestedQuantity": Json(100)]));
    assert(throws!ValidationException(() { orders.update(planner, order.id, j(`{"status":"confirmed","confirmedQuantity":60}`)); }));
    auto partial = orders.update(planner, order.id, j(`{"status":"partiallyConfirmed","confirmedQuantity":60}`));
    assert(partial.confirmedBy == "planner" && partial.confirmedDate.length == 10);
    orders.update(planner, order.id, j(`{"status":"released"}`));
    assert(throws!ConflictException(() { orders.update(planner, order.id, j(`{"status":"open"}`)); }));

    // scenarios: adoption is a sign-off
    auto scenarios = c.useCase!Scenario;
    auto sc = scenarios.create(planner, Json(["name": Json("Promo +15 %"), "planningAreaId": Json(area.id),
        "demandChangePercent": Json(15)]));
    assert(throws!ConflictException(() { scenarios.update(manager, sc.id, j(`{"status":"adopted"}`)); }));
    assert(scenarios.update(planner, sc.id, j(`{"status":"simulated"}`)).simulatedAt.length);
    scenarios.update(planner, sc.id, j(`{"status":"underReview"}`));
    assert(throws!AccessDeniedException(() { scenarios.update(planner, sc.id, j(`{"status":"adopted"}`)); }));
    assert(scenarios.update(manager, sc.id, j(`{"status":"adopted"}`)).adoptedBy == "manager");

    // overview reflects attention items and accuracy
    auto o = c.overview.overview(manager);
    assert(o["alerts"]["capacityOverloads"].get!long == 1);   // the released supply plan is still above capacity
    assert(o["accuracy"]["demandPlans"].get!long == 1);
    assert(o["cycles"].length == 0);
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
        c.iam.create(admin, j(`{"username":"planner","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Approver"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, j(`{"username":"ops","password":"Operator12345","roles":["Planner","PlanningManager"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    assert(opsPrincipal.has(Scope.Approve) && !opsPrincipal.has(Scope.Admin));
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["Planner", "PlanningManager"]);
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
    assert(c.useCase!PlanningArea.list(admin, ListQuery.init).total == 3);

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
    assert(o["alerts"]["demandAwaitingApproval"].get!long == 1);
    assert(o["alerts"]["capacityOverloads"].get!long == 1);
    assert(o["alerts"]["stockRisks"].get!long == 1);
    assert(o["alerts"]["scenariosUnderReview"].get!long == 1);
    assert(o["cycles"].length == 3);
    auto dec = c.sopReadiness.readiness(admin, "SOP-0001");
    assert(!dec.ready && dec.blockers == ["gate.unapprovedDemand", "gate.supplyCoverage", "gate.openWorkspaces"]);
    assert(dec.warnings == ["gate.capacityOverloads", "gate.stockRisks"]);
    assert(c.sopReadiness.readiness(admin, "SOP-0004").ready);
}
