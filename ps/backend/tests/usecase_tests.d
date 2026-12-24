/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique numbers, lifecycle
/// rules, frozen projects, the work breakdown structure and network, the project team, milestones, costs with budget
/// availability control and their roll-up, project structure and cost report, overdue monitoring, notifications,
/// central search, the overview, authentication with tenants and lockout, user and role management, and multi-tenancy
/// (isolation, onboarding, suspension).
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.ps;

private enum demoPassword = "DemoUser12345";

private Container testContainer() {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.demoPassword = demoPassword;
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    config.seedDemoData = false;
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    return c;
}

private Principal login(Container c, string user, string password = demoPassword, string tenant = "") {
    return c.authentication.login(tenant, user, password).principal;
}

private bool throws(E)(scope void delegate() dg) {
    try dg();
    catch (E) return true;
    return false;
}

private Json j(string text) {
    return parseJsonString(text);
}

/// True if the inbox of the user holds a notification with that message key.
private bool notified(Container c, const ref Principal user, string messageKey) @trusted {
    foreach (n; c.notifications.inbox(user, null)["items"].byValue)
        if (n["messageKey"].get!string == messageKey) return true;
    return false;
}

/// A small project: PRJ-1 (released) with the elements W1 > W2 and W3, activity A1 (released) in W2 and A2 after it.
private void hall(Container c, const ref Principal planner, const ref Principal manager) {
    c.useCase!Project.create(planner, j(`{"id":"PRJ-1","projectDefinition":"P-100","name":"Production hall","projectManager":"manager"}`));
    c.useCase!Project.update(manager, "PRJ-1", j(`{"status":"released"}`));
    auto elements = c.useCase!WBSElement;
    elements.create(planner, j(`{"id":"W1","projectId":"PRJ-1","wbsCode":"P-100.1","name":"Construction","status":"released"}`));
    elements.create(planner, j(`{"id":"W2","projectId":"PRJ-1","wbsCode":"P-100.1.1","name":"Foundations","parentId":"W1","status":"released"}`));
    elements.create(planner, j(`{"id":"W3","projectId":"PRJ-1","wbsCode":"P-100.2","name":"Commissioning"}`));
    auto activities = c.useCase!NetworkActivity;
    activities.create(planner, j(`{"id":"A1","projectId":"PRJ-1","wbsElementId":"W2","activityNumber":"0010","name":"Excavation",
        "plannedWork":100,"status":"released"}`));
    activities.create(planner, j(`{"id":"A2","projectId":"PRJ-1","wbsElementId":"W2","activityNumber":"0020","name":"Concrete",
        "plannedWork":300,"predecessors":"A1"}`));
}

// Generic interactor: authorization per scope, validation, unique numbers, lifecycle, decisions and frozen projects
unittest {
    auto c = testContainer();
    auto member = login(c, "member");
    auto planner = login(c, "planner");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    hall(c, planner, manager);
    auto projects = c.useCase!Project;

    auto p = projects.get(viewer, "PRJ-1");
    assert(p.tenantId == defaultTenant && p.createdBy == "planner" && p.status == ProjectStatus.released);
    assert(p.releasedBy == "manager" && p.releasedAt.length && p.actualStartDate.length == 10);
    assert(notified(c, member, "notification.project.released"));
    auto own = projects.create(planner, j(`{"projectDefinition":" P-200 ","name":"Second"}`));
    assert(own.id[0 .. 4] == "PRJ-" && own.projectDefinition == "P-200" && own.currency == "EUR");

    // viewers and members of the project team read but do not plan
    assert(projects.list(viewer, ListQuery.init).total == 2);
    assert(throws!AccessDeniedException(() { projects.create(viewer, j(`{"projectDefinition":"X","name":"X"}`)); }));
    assert(throws!AccessDeniedException(() { projects.create(member, j(`{"projectDefinition":"X","name":"X"}`)); }));
    // numbers and keys are unique, keys are checked, values validated, references must exist
    assert(throws!ConflictException(() { projects.create(planner, j(`{"projectDefinition":"P-100","name":"X"}`)); }));
    assert(throws!ConflictException(() { projects.create(planner, j(`{"id":"PRJ-1","projectDefinition":"X","name":"X"}`)); }));
    assert(throws!ValidationException(() { projects.create(planner, j(`{"id":"a/b","projectDefinition":"X","name":"X"}`)); }));
    assert(throws!ValidationException(() { projects.create(planner, j(`{"name":"X"}`)); }));
    assert(throws!ValidationException(() { projects.create(planner, j(`{"projectDefinition":"X","name":"X",
        "plannedStartDate":"2026-12-09","plannedFinishDate":"2026-12-01"}`)); }));
    assert(throws!ValidationException(() { c.useCase!WBSElement.create(planner, j(`{"projectId":"PRJ-9","wbsCode":"X"}`)); }));
    // system values are never taken from clients
    auto forged = projects.create(planner, j(`{"projectDefinition":"P-300","name":"Forged","totalBudget":1000,"budgetHealth":"ok","releasedBy":"me"}`));
    assert(forged.totalBudget == 0 && forged.budgetHealth == BudgetHealth.none && !forged.releasedBy.length);

    // lifecycle: no skipping; releasing, locking and closing are decisions
    assert(throws!AccessDeniedException(() { projects.update(planner, own.id, j(`{"status":"released"}`)); }));
    assert(throws!AccessDeniedException(() { projects.create(planner, j(`{"projectDefinition":"X","name":"X","status":"released"}`)); }));
    assert(throws!ConflictException(() { projects.update(manager, own.id, j(`{"status":"closed"}`)); }));

    // a locked project is frozen with its objects; unlocking returns to the status before the lock
    projects.update(manager, "PRJ-1", j(`{"status":"locked"}`));
    assert(throws!ConflictException(() { projects.update(manager, "PRJ-1", j(`{"name":"changed"}`)); }));
    assert(throws!ConflictException(() { c.useCase!WBSElement.update(planner, "W3", j(`{"name":"changed"}`)); }));
    assert(throws!ConflictException(() { c.useCase!NetworkActivity.update(member, "A1", j(`{"actualWork":10}`)); }));
    assert(throws!ConflictException(() { c.useCase!NetworkActivity.remove(planner, "A2"); }));
    assert(throws!ConflictException(() { projects.update(manager, "PRJ-1", j(`{"status":"created"}`)); }));
    immutable releasedAt = p.releasedAt;
    p = projects.update(manager, "PRJ-1", j(`{"status":"released"}`));
    assert(p.releasedAt == releasedAt);
    projects.update(manager, own.id, j(`{"status":"locked"}`));
    assert(throws!ConflictException(() { projects.update(manager, own.id, j(`{"status":"released"}`)); }));   // never released
    projects.update(manager, own.id, j(`{"status":"created"}`));

    // projects with objects are kept; an empty one may be deleted
    assert(throws!ConflictException(() { projects.remove(planner, "PRJ-1"); }));
    projects.remove(planner, own.id);

    Principal nobody;
    nobody.userId = "x";
    nobody.tenantId = defaultTenant;
    assert(throws!AccessDeniedException(() { projects.list(nobody, ListQuery.init); }));
}

// Work breakdown structure and network: hierarchy, cycles, project borders, release, closing
unittest {
    auto c = testContainer();
    auto planner = login(c, "planner");
    auto manager = login(c, "manager");
    hall(c, planner, manager);
    auto elements = c.useCase!WBSElement;
    auto activities = c.useCase!NetworkActivity;

    assert(elements.get(planner, "W1").level == 1 && elements.get(planner, "W2").level == 2);
    assert(throws!ValidationException(() { elements.update(planner, "W1", j(`{"parentId":"W2"}`)); }));
    assert(throws!ValidationException(() { elements.update(planner, "W1", j(`{"parentId":"W1"}`)); }));
    // moving an element moves the levels below it
    elements.update(planner, "W1", j(`{"parentId":"W3"}`));
    assert(elements.get(planner, "W2").level == 3);
    elements.update(planner, "W1", j(`{"parentId":""}`));
    assert(elements.get(planner, "W2").level == 2);

    // codes are unique within the project, objects stay in their project
    assert(throws!ConflictException(() { elements.create(planner, j(`{"projectId":"PRJ-1","wbsCode":"P-100.1"}`)); }));
    c.useCase!Project.create(planner, j(`{"id":"PRJ-2","projectDefinition":"P-200","name":"Other"}`));
    elements.create(planner, j(`{"id":"X1","projectId":"PRJ-2","wbsCode":"P-100.1"}`));
    assert(throws!ValidationException(() { elements.update(planner, "X1", j(`{"projectId":"PRJ-1"}`)); }));
    assert(throws!ValidationException(() { elements.update(planner, "X1", j(`{"parentId":"W1"}`)); }));
    assert(throws!ValidationException(() { activities.update(planner, "A1", j(`{"wbsElementId":"X1"}`)); }));
    // nothing is released in a project that is not released
    assert(throws!ConflictException(() { elements.update(planner, "X1", j(`{"status":"released"}`)); }));

    // predecessors exist in the project and form no cycle; they are kept while they are used
    assert(throws!ValidationException(() { activities.update(planner, "A1", j(`{"predecessors":"A2"}`)); }));
    assert(throws!ValidationException(() { activities.update(planner, "A1", j(`{"predecessors":"A1"}`)); }));
    assert(throws!ValidationException(() { activities.update(planner, "A1", j(`{"predecessors":"A9"}`)); }));
    assert(throws!ConflictException(() { activities.remove(planner, "A1"); }));

    // closing needs everything below to be finished
    elements.update(planner, "W2", j(`{"status":"technically_completed"}`));
    assert(throws!ConflictException(() { elements.update(planner, "W2", j(`{"status":"closed"}`)); }));
    c.useCase!Project.update(planner, "PRJ-1", j(`{"status":"technically_completed"}`));
    assert(notified(c, manager, "notification.project.completed"));
    assert(throws!ConflictException(() { c.useCase!Project.update(manager, "PRJ-1", j(`{"status":"closed"}`)); }));
    c.useCase!Project.update(manager, "PRJ-1", j(`{"status":"released"}`));
    activities.update(planner, "A1", j(`{"status":"confirmed"}`));
    activities.remove(planner, "A2");
    elements.update(planner, "W2", j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { elements.update(planner, "W2", j(`{"name":"changed"}`)); }));
    assert(throws!ValidationException(() { elements.update(planner, "W3", j(`{"parentId":"W2"}`)); }));
    assert(throws!ConflictException(() { c.useCase!ProjectCost.create(planner, j(`{"projectId":"PRJ-1","wbsElementId":"W2","plannedCost":5}`)); }));
    elements.update(planner, "W1", j(`{"status":"technically_completed"}`));
    elements.remove(planner, "W3");
    c.useCase!Project.update(planner, "PRJ-1", j(`{"status":"technically_completed"}`));
    c.useCase!Project.update(manager, "PRJ-1", j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { c.useCase!Project.update(manager, "PRJ-1", j(`{"name":"changed"}`)); }));
    assert(throws!ConflictException(() { c.useCase!Project.update(manager, "PRJ-1", j(`{"status":"released"}`)); }));
}

// The project team confirms work and reports milestones; progress rolls up
unittest {
    auto c = testContainer();
    auto member = login(c, "member");
    auto planner = login(c, "planner");
    auto manager = login(c, "manager");
    hall(c, planner, manager);
    auto activities = c.useCase!NetworkActivity;
    auto milestones = c.useCase!Milestone;

    auto a = activities.update(member, "A1", j(`{"actualWork":60,"description":"rock layer","name":"Excavation"}`));
    assert(a.remainingWork == 40 && a.progress == 60);
    assert(c.useCase!WBSElement.get(member, "W1").progress == 15);              // 60 % of 100 h, 0 % of 300 h
    assert(c.useCase!Project.get(member, "PRJ-1").progress == 15);
    assert(throws!AccessDeniedException(() { activities.update(member, "A1", j(`{"plannedWork":10}`)); }));
    assert(throws!AccessDeniedException(() { activities.update(member, "A2", j(`{"status":"released"}`)); }));
    assert(throws!ValidationException(() { activities.update(member, "A2", j(`{"actualWork":5}`)); }));      // not released
    assert(throws!AccessDeniedException(() { activities.create(member, j(`{"projectId":"PRJ-1","activityNumber":"0099"}`)); }));
    a = activities.update(member, "A1", j(`{"status":"confirmed"}`));
    assert(a.progress == 100 && a.remainingWork == 0 && a.actualFinishDate.length == 10);
    assert(throws!AccessDeniedException(() { activities.update(member, "A1", j(`{"status":"released"}`)); }));
    assert(throws!AccessDeniedException(() { activities.remove(member, "A1"); }));

    auto m = milestones.create(planner, j(`{"id":"M1","projectId":"PRJ-1","activityId":"A1","name":"Pit accepted",
        "category":"billingMilestone","billingAmount":5000,"plannedDate":"2099-01-01"}`));
    assert(m.wbsElementId == "W2" && m.currency == "EUR" && m.milestoneNumber == "M1" && !m.overdue);
    assert(throws!ValidationException(() { milestones.update(member, "M1", j(`{"actualDate":"2026-12-01"}`)); }));
    assert(throws!AccessDeniedException(() { milestones.update(member, "M1", j(`{"billingAmount":1}`)); }));
    assert(throws!ValidationException(() { milestones.update(planner, "M1", j(`{"wbsElementId":"W3"}`)); }));  // other element than A1
    m = milestones.update(member, "M1", j(`{"isReached":true}`));
    assert(m.actualDate.length == 10 && notified(c, manager, "notification.milestone.billing"));
    m = milestones.update(member, "M1", j(`{"isReached":false}`));
    assert(!m.actualDate.length);
}

// Costs and budgets: roll-up, availability control, currency, decisions; structure and cost report
unittest {
    auto c = testContainer();
    auto member = login(c, "member");
    auto planner = login(c, "planner");
    auto manager = login(c, "manager");
    hall(c, planner, manager);
    auto projects = c.useCase!Project;
    auto costs = c.useCase!ProjectCost;
    auto budgets = c.useCase!ProjectBudget;
    projects.update(planner, "PRJ-1", j(`{"budgetControlActive":true}`));

    // budget: planned -> approved -> released are decisions; from then on only the manager changes it
    auto b = budgets.create(planner, j(`{"id":"B1","projectId":"PRJ-1","originalBudget":900,"supplementBudget":100}`));
    assert(b.currentBudget == 1000 && b.availableBudget == 1000 && b.currency == "EUR");
    assert(projects.get(planner, "PRJ-1").totalBudget == 0);                    // not released yet
    assert(throws!AccessDeniedException(() { budgets.update(planner, "B1", j(`{"status":"approved"}`)); }));
    assert(throws!ConflictException(() { budgets.update(manager, "B1", j(`{"status":"released"}`)); }));
    budgets.update(manager, "B1", j(`{"status":"approved"}`));
    assert(throws!AccessDeniedException(() { budgets.update(planner, "B1", j(`{"originalBudget":5000}`)); }));
    budgets.update(manager, "B1", j(`{"status":"released"}`));
    auto p = projects.get(planner, "PRJ-1");
    assert(p.totalBudget == 1000 && p.budgetHealth == BudgetHealth.ok);
    assert(throws!ConflictException(() { budgets.remove(manager, "B1"); }));
    budgets.create(planner, j(`{"id":"B0","projectId":"PRJ-1"}`));
    assert(throws!ValidationException(() { budgets.update(manager, "B0", j(`{"status":"approved"}`)); }));      // empty
    budgets.remove(planner, "B0");

    // costs: defaults, roll-up to activity, elements, budget and project
    assert(throws!AccessDeniedException(() { costs.create(member, j(`{"projectId":"PRJ-1","actualCost":1}`)); }));
    assert(throws!ValidationException(() { costs.create(planner, j(`{"projectId":"PRJ-1","currency":"USD","actualCost":1}`)); }));
    auto k = costs.create(planner, j(`{"id":"C1","projectId":"PRJ-1","activityId":"A1","plannedCost":"800","actualCost":500,
        "committedCost":100,"postingDate":"2026-12-10"}`));
    assert(k.wbsElementId == "W2" && k.fiscalYear == "2026" && k.period == "12" && k.remainingCost == 200 && k.documentNumber == "C1");
    assert(c.useCase!NetworkActivity.get(planner, "A1").actualCost == 500);
    assert(c.useCase!WBSElement.get(planner, "W1").actualCost == 500 && c.useCase!WBSElement.get(planner, "W3").actualCost == 0);
    b = budgets.get(planner, "B1");
    assert(b.assignedBudget == 600 && b.availableBudget == 400);
    p = projects.get(planner, "PRJ-1");
    assert(p.totalPlannedCost == 800 && p.totalActualCost == 500 && p.totalCommittedCost == 100 && p.budgetUsage == 60);

    // availability control counts the record itself only once
    assert(throws!ConflictException(() { costs.create(planner, j(`{"projectId":"PRJ-1","actualCost":400.01}`)); }));
    costs.update(planner, "C1", j(`{"actualCost":850}`));
    assert(projects.get(planner, "PRJ-1").budgetHealth == BudgetHealth.warning);
    assert(notified(c, manager, "notification.project.budgetWarning"));
    assert(throws!ConflictException(() { costs.update(planner, "C1", j(`{"actualCost":950}`)); }));
    costs.create(planner, j(`{"projectId":"PRJ-1","plannedCost":99999}`));        // planning is not limited
    // a budget of an element covers the elements below it
    budgets.create(planner, j(`{"id":"B2","projectId":"PRJ-1","wbsElementId":"W1","originalBudget":960}`));
    budgets.update(manager, "B2", j(`{"status":"approved"}`));
    budgets.update(manager, "B2", j(`{"status":"released"}`));
    assert(budgets.get(planner, "B2").availableBudget == 10);
    assert(projects.get(planner, "PRJ-1").totalBudget == 1000);                 // distributed, not added
    assert(throws!ConflictException(() { costs.create(planner, j(`{"projectId":"PRJ-1","wbsElementId":"W2","actualCost":11}`)); }));
    costs.create(planner, j(`{"id":"C3","projectId":"PRJ-1","wbsElementId":"W3","actualCost":11}`));
    costs.remove(planner, "C3");

    // without control the budget may be exceeded and is reported; a locked budget takes no costs at all
    projects.update(planner, "PRJ-1", j(`{"budgetControlActive":false}`));
    costs.update(planner, "C1", j(`{"actualCost":1200}`));
    assert(projects.get(planner, "PRJ-1").budgetHealth == BudgetHealth.exceeded);
    assert(notified(c, manager, "notification.project.budgetExceeded"));
    budgets.update(manager, "B1", j(`{"status":"locked"}`));
    assert(throws!ConflictException(() { costs.update(planner, "C1", j(`{"actualCost":1300}`)); }));
    costs.update(planner, "C1", j(`{"actualCost":300}`));                       // credits stay possible
    assert(projects.get(planner, "PRJ-1").totalActualCost == 300);

    // the currency is fixed once amounts exist; costs need a released project
    assert(throws!ConflictException(() { projects.update(planner, "PRJ-1", j(`{"currency":"USD"}`)); }));
    projects.create(planner, j(`{"id":"PRJ-2","projectDefinition":"P-200","name":"Other"}`));
    projects.update(planner, "PRJ-2", j(`{"currency":"USD"}`));
    assert(throws!ConflictException(() { costs.create(planner, j(`{"projectId":"PRJ-2","actualCost":1}`)); }));
    assert(costs.create(planner, j(`{"projectId":"PRJ-2","plannedCost":1}`)).currency == "USD");

    auto s = c.operations.structure(member, "PRJ-1");
    string[] order;
    foreach (e; s["entries"].byValue) order ~= e["id"].get!string;
    assert(order == ["W1", "W2", "A1", "A2", "W3"]);
    assert(s["entries"][2]["depth"].get!long == 2 && s["entries"][0]["actualCost"].get!double == 300);
    auto r = c.operations.costReport(member, "PRJ-1");
    assert(r["actual"].get!double == 300 && r["budget"].get!double == 1000 && r["available"].get!double == 600);
    assert(r["categories"].length == 1 && r["budgets"].length == 2);
    assert(throws!NotFoundException(() { c.operations.costReport(member, "PRJ-404"); }));
}

// Housekeeping, notifications, central search and the overview
unittest {
    auto c = testContainer();
    auto member = login(c, "member");
    auto planner = login(c, "planner");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    hall(c, planner, manager);
    c.useCase!Milestone.create(planner, j(`{"id":"M1","projectId":"PRJ-1","name":"Topping out","plannedDate":"2099-01-01"}`));

    // move the dates into the past behind the use cases' back (as time passes)
    Milestone m;
    c.repository!Milestone.tryFind(defaultTenant, "M1", m);
    m.plannedDate = "2026-01-01";
    c.repository!Milestone.save(m);
    NetworkActivity a;
    c.repository!NetworkActivity.tryFind(defaultTenant, "A1", a);
    a.plannedFinishDate = "2026-01-01";
    c.repository!NetworkActivity.save(a);
    runHousekeeping(c);
    assert(c.useCase!Milestone.get(viewer, "M1").overdue && c.useCase!NetworkActivity.get(viewer, "A1").overdue);
    assert(notified(c, manager, "notification.milestones.overdue"));
    assert(!notified(c, planner, "notification.milestones.overdue"));             // the project manager is known
    auto before = c.notifications.inbox(manager, null)["items"].length;
    runHousekeeping(c);
    assert(c.notifications.inbox(manager, null)["items"].length == before);        // notified once
    c.useCase!Milestone.update(member, "M1", j(`{"isReached":true}`));
    assert(!c.useCase!Milestone.get(viewer, "M1").overdue);

    // central search over all entity sets
    assert(c.search.search(viewer, "excavation", 5)["total"].get!long >= 1);
    assert(c.search.search(viewer, "P-100", 5)["total"].get!long >= 1);

    // overview: tiles, metrics, attention; amounts per currency
    c.useCase!Project.create(planner, j(`{"projectDefinition":"P-900","name":"Dollar project","currency":"USD"}`));
    auto o = c.overview.overview(viewer);
    assert(o["tiles"].length == 6 && o["metrics"]["activeProjects"].get!long == 2 && o["metrics"]["overdueActivities"].get!long == 1);
    assert(o["alerts"]["overdueActivities"].get!long == 1 && o["alerts"]["projectsToRelease"].get!long == 1);
    assert(o["finances"].length == 2 && o["approvals"].length == 1);
    foreach (x; attentionCatalog) assert(x.key in o["alerts"], x.key);
    assert(c.overview.attention(viewer)["total"].get!long == 1);
}

// Authentication: tenant sign-in, lockout, password change, profile
unittest {
    auto c = testContainer();
    auto r = c.authentication.login("", "admin", "Bootstrap12345");
    assert(r.principal.tenantId == defaultTenant && r.principal.has(Scope.Admin) && r.principal.has(Scope.TenantAdmin));
    assert(r.token.token.length > 20);
    assert(throws!AuthenticationException(() { c.authentication.login("default", "admin", "wrong"); }));
    assert(throws!AuthenticationException(() { c.authentication.login("nosuchtenant", "admin", "Bootstrap12345"); }));

    // lockout after too many failures
    foreach (i; 0 .. c.config.auth.maxFailedLogins)
        throws!AuthenticationException(() { c.authentication.login("", "viewer", "wrong"); });
    assert(throws!PsException(() { c.authentication.login("", "viewer", demoPassword); }));

    // password change checks the current password and the policy
    auto planner = login(c, "planner");
    assert(throws!ValidationException(() { c.authentication.changePassword(planner, "wrong", "NewPassword123"); }));
    assert(throws!ValidationException(() { c.authentication.changePassword(planner, demoPassword, "short"); }));
    c.authentication.changePassword(planner, demoPassword, "NewPassword123");
    assert(login(c, "planner", "NewPassword123").username == "planner");

    // profile
    User u;
    assert(c.authentication.updateProfile(planner, "Paula P.", "paula@example.com", "de", u));
    assert(u.displayName == "Paula P." && u.language == "de");
    assert(throws!ValidationException(() { User x; c.authentication.updateProfile(planner, "Paula", "not-an-email", "en", x); }));
}

// User and role management: custom roles, grantable scopes, last administrator, roles in use
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto planner = login(c, "planner");

    assert(throws!AccessDeniedException(() { c.iam.list(planner); }));
    auto roles = c.roleManagement;
    auto quality = roles.create(admin, j(`{"name":"ShiftLead","description":"Shift lead","scopes":["Collaborate"]}`));
    assert(quality.scopes.canFind("Display") && quality.scopes.canFind("Collaborate"));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"ShiftLead","scopes":["Edit"]}`)); }));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"Operator","scopes":["TenantAdmin"]}`)); }));
    assert(throws!ValidationException(() { roles.update(admin, quality.id, j(`{"name":"Renamed"}`)); }));

    auto user = c.iam.create(admin, j(`{"username":"sl1","displayName":"Shift Lead","roles":["ShiftLead"],"password":"ShiftLeadPass123"}`));
    auto sq = login(c, "sl1", "ShiftLeadPass123");
    assert(sq.has(Scope.Collaborate) && !sq.has(Scope.Edit));
    // roles still assigned cannot be deleted; built-in roles never
    assert(throws!ConflictException(() { roles.remove(admin, quality.id); }));
    c.iam.update(admin, user.id, j(`{"roles":["Viewer"]}`));
    roles.remove(admin, quality.id);
    assert(throws!PsException(() { roles.remove(admin, "Viewer"); }));

    // the last administrator cannot lock themselves out
    assert(throws!PsException(() { c.iam.update(admin, admin.userId, j(`{"active":false}`)); }));
    // audit log records the changes
    assert(c.iam.auditTrail(admin, 100).length > 0);
}

// Multi-tenancy: isolation, onboarding with a first administrator, user limit, suspension, offboarding
unittest {
    auto c = testContainer();
    auto operator = login(c, "admin", "Bootstrap12345");
    auto planner = login(c, "planner");

    // only platform operators of the provider tenant manage tenants
    assert(throws!AccessDeniedException(() { c.tenants.list(planner); }));
    auto created = c.tenants.create(operator, j(`{"id":"globex","name":"Globex Machines","maxUsers":2,
        "adminUsername":"admin","adminPassword":"Globex-Secure-26"}`));
    assert(created["id"].get!string == "globex");
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"Globex!","name":"x","adminPassword":"Globex-Secure-26"}`)); }));
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"globex","name":"x","adminPassword":"Globex-Secure-26"}`)); }));

    // the tenant administrator works in its own tenant only
    auto globex = login(c, "admin", "Globex-Secure-26", "globex");
    assert(globex.tenantId == "globex" && globex.has(Scope.Admin) && !globex.has(Scope.TenantAdmin));
    assert(throws!AccessDeniedException(() { c.tenants.list(globex); }));
    auto projects = c.useCase!Project;
    projects.create(globex, j(`{"id":"PRJ-1","projectDefinition":"P-1","name":"Globex works"}`));
    projects.create(planner, j(`{"id":"PRJ-1","projectDefinition":"P-1","name":"Provider works"}`));   // same key, other tenant
    assert(projects.list(globex, ListQuery.init).total == 1);
    assert(projects.list(planner, ListQuery.init).total == 1);
    assert(projects.list(planner, ListQuery.init).items[0].name == "Provider works");
    assert(projects.get(globex, "PRJ-1").name == "Globex works");
    auto own = projects.create(planner, j(`{"projectDefinition":"P-2","name":"Provider pump house"}`));
    assert(throws!NotFoundException(() { projects.get(globex, own.id); }));
    // references are resolved within the tenant only
    assert(throws!ValidationException(() { c.useCase!WBSElement.create(globex, j(`{"wbsCode":"X","projectId":"` ~ own.id ~ `"}`)); }));
    projects.remove(planner, own.id);
    assert(c.search.search(globex, "Provider works")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"planner","roles":["ProjectPlanner"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(projects.list(planner, ListQuery.init).total == 1);
}

// Demo data: every record of the seed file is valid against the domain rules
unittest {
    import std.file : exists;

    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.demoPassword = demoPassword;
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    config.seedDemoData = true;
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    if (!exists("data/seed/demo.json")) return;
    seedDemoData(c);
    auto viewer = login(c, "viewer");
    static foreach (T; BusinessEntities)
        foreach (item; c.useCase!T.list(viewer, ListQuery.init).items)
            assert(validateEntity(item).length == 0, T.entitySet ~ " " ~ item.id);
    auto o = c.overview.overview(viewer);
    assert(o["metrics"]["activeProjects"].get!long > 0 && o["hotspots"].length > 0 && o["finances"][0]["actual"].get!double > 0);
    foreach (x; attentionCatalog) assert(o["alerts"][x.key].get!long > 0, x.key);     // the demo shows every situation
    auto acme = login(c, "planner", demoPassword, "acme");
    assert(c.useCase!Project.list(acme, ListQuery.init).total == 1);
}
