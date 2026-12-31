/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, lifecycle / approval rules, authentication lockout and IAM guards.
module usecase_tests;

import vibe.data.json : Json, parseJsonString;
import uim.platform.defense;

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

unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto planner = login(c, "planner", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto missions = c.useCase!MissionPlan;

    // create + generated key + audit trail
    auto m = missions.create(planner, parseJsonString(`{"reference":"OP-1","name":"Northern Shield","region":"North"}`));
    assert(m.id.length && m.id[0 .. 4] == "MIS-");
    assert(m.tenantId == defaultTenant && m.createdBy == "planner");

    // viewers can read but not write
    assert(missions.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { missions.create(viewer, parseJsonString(`{"reference":"X","name":"Y"}`)); }));

    // validation returns all field errors
    try {
        missions.create(planner, parseJsonString(`{"plannedStart":"2026-05-02","plannedEnd":"2026-05-01"}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 3);
    }

    // lifecycle: planned → inOperation is not allowed
    assert(throws!ConflictException(() { missions.update(planner, m.id, parseJsonString(`{"status":"inOperation"}`)); }));
    assert(missions.update(planner, m.id, parseJsonString(`{"status":"preparing"}`)).status == MissionStatus.preparing);

    // search, filter, paging
    missions.create(planner, parseJsonString(`{"reference":"OP-2","name":"Southern Aid","region":"South"}`));
    ListQuery q;
    q.search = "southern";
    assert(missions.list(planner, q).total == 1);
    q = ListQuery.init;
    q.filters["region"] = "North";
    assert(missions.list(planner, q).items[0].reference == "OP-1");
    q = ListQuery.init;
    q.top = 1;
    auto page = missions.list(planner, q);
    assert(page.items.length == 1 && page.total == 2);

    // references must exist in the same tenant
    auto exercises = c.useCase!Exercise;
    assert(throws!ValidationException(() {
        exercises.create(planner, parseJsonString(`{"reference":"EX-1","name":"Drill","missionPlanId":"MIS-NOPE"}`));
    }));
    auto ex = exercises.create(planner, Json(["reference": Json("EX-1"), "name": Json("Drill"), "missionPlanId": Json(m.id)]));
    assert(ex.missionPlanId == m.id);

    // tenant isolation
    Principal foreign = planner;
    foreign.tenantId = "other";
    assert(missions.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { missions.get(foreign, m.id); }));

    // duplicate client keys are rejected
    missions.create(planner, parseJsonString(`{"id":"OFFLINE-1","reference":"OP-3","name":"Captured offline"}`));
    assert(throws!ConflictException(() {
        missions.create(planner, parseJsonString(`{"id":"OFFLINE-1","reference":"OP-4","name":"Again"}`));
    }));

    // overview KPIs
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["total"].get!long == 3);
    assert(admin.has(Scope.Admin));
}

unittest {
    auto c = testContainer();
    auto planner = login(c, "planner", "DemoUser12345");
    auto approver = login(c, "approver", "DemoUser12345");
    auto contingent = c.useCase!Contingent.create(planner, parseJsonString(`{"code":"C-1","name":"1st Logistics"}`));

    auto orders = c.useCase!RedeploymentOrder;
    auto order = orders.create(planner, Json(["contingentId": Json(contingent.id),
        "originLocationId": Json("BASE"), "destinationLocationId": Json("FOB-7")]));

    // planners cannot approve, approvers can change the status only
    assert(throws!AccessDeniedException(() { orders.update(planner, order.id, parseJsonString(`{"status":"approved"}`)); }));
    assert(throws!AccessDeniedException(() { orders.update(approver, order.id, parseJsonString(`{"reason":"x"}`)); }));
    auto approved = orders.update(approver, order.id, parseJsonString(`{"status":"approved"}`));
    assert(approved.status == RedeploymentStatus.approved && approved.approvedBy == "approver");

    // readiness status is derived when not given
    auto profile = c.useCase!ReadinessProfile.create(planner, Json(["contingentId": Json(contingent.id),
        "personnelReadyPercent": Json(95), "equipmentReadyPercent": Json(30), "supplyReadyPercent": Json(90)]));
    assert(profile.status == ReadinessStatus.critical);
}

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
    c.iam.update(admin, viewer.id, parseJsonString(`{"unlock":true}`));
    auto result = c.authentication.login("viewer", "DemoUser12345");
    auto principal = c.tokens.verify(result.token.token);
    assert(principal.username == "viewer" && principal.has(Scope.Display) && !principal.has(Scope.Edit));
    c.authentication.logout(principal);
    assert(throws!AuthenticationException(() { c.tokens.verify(result.token.token); }));

    // IAM guards: password policy, unique usernames, no self-lockout, last admin
    assert(throws!ValidationException(() {
        c.iam.create(admin, parseJsonString(`{"username":"weak","password":"short","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, parseJsonString(`{"username":"planner","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, parseJsonString(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, parseJsonString(`{"username":"ops","password":"Operator12345","roles":["Planner","Approver"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["Planner", "Approver"]);
}

/// Session security: live roles, ended sessions, forced password change.
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto session = c.authentication.login("planner", "DemoUser12345");
    immutable token = session.token.token;
    immutable id = session.user.id;
    assert(c.authentication.authenticate(token).has(Scope.Edit));

    // a role change applies to tokens that are already issued
    c.iam.update(admin, id, parseJsonString(`{"roles":["Viewer"]}`));
    auto p = c.authentication.authenticate(token);
    assert(!p.has(Scope.Edit) && p.has(Scope.Display) && p.tokenId == session.token.tokenId);

    // an administrator ends all sessions
    c.iam.update(admin, id, parseJsonString(`{"endSessions":true}`));
    assert(throws!AuthenticationException(() { c.authentication.authenticate(token); }));

    // a reset password ends sessions and has to be changed; the change returns a usable session
    immutable second = c.authentication.login("planner", "DemoUser12345").token.token;
    c.iam.update(admin, id, parseJsonString(`{"password":"ResetByAdmin1"}`));
    assert(throws!AuthenticationException(() { c.authentication.authenticate(second); }));
    auto initial = c.authentication.login("planner", "ResetByAdmin1");
    assert(initial.principal.mustChangePassword);
    assert(throws!ValidationException(() {
        c.authentication.changePassword(initial.principal, "ResetByAdmin1", "ResetByAdmin1");
    }));
    auto changed = c.authentication.changePassword(initial.principal, "ResetByAdmin1", "MyOwnSecret77");
    assert(!c.authentication.authenticate(changed.token.token).mustChangePassword);
    assert(throws!AuthenticationException(() { c.authentication.authenticate(initial.token.token); }));

    // deactivation and reactivation do not revive old tokens
    c.iam.update(admin, id, parseJsonString(`{"active":false}`));
    c.iam.update(admin, id, parseJsonString(`{"active":true}`));
    assert(throws!AuthenticationException(() { c.authentication.authenticate(changed.token.token); }));
}

/// Validation of user data.
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");

    string[] keys(string payload) {
        try c.iam.create(admin, parseJsonString(payload));
        catch (ValidationException e) {
            string[] result;
            foreach (f; e.fieldErrors) result ~= f.messageKey;
            return result;
        }
        return null;
    }

    assert(keys(`{"username":"a b<c","password":"Another12345"}`) == ["validation.usernameFormat"]);
    assert(keys(`{"username":"mail1","password":"Another12345","email":"nobody"}`) == ["validation.email"]);
    assert(keys(`{"username":"lang1","password":"Another12345","language":"xx"}`) == ["validation.language"]);
    assert(keys(`{"username":"ok.user_1","password":"Another12345","email":"ok@example.org","language":"ja"}`) is null);
    User created;
    assert(c.users.tryFindByUsername("ok.user_1", created) && created.mustChangePassword && created.language == "ja");
}
