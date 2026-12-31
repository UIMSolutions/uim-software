/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, validation, referential integrity, unique keys,
/// the location hierarchy, lifecycle rules and approvals, corrective maintenance (notification → order →
/// release → execution → completion → closing), equipment availability, preventive maintenance scheduling,
/// equipment history, the overview, header notifications, central search, profile, authentication lockout,
/// IAM guards and multi-tenancy (onboarding, isolation, platform privileges, suspension, offboarding, SaaS).
module backend.tests.usecase_tests;

import std.algorithm : canFind;
import vibe.data.json : Json, parseJsonString;
import uim.platform.eam;

private enum adminPassword = "Bootstrap12345";
private enum demoPassword = "DemoUser12345";

private Container testContainer() {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = adminPassword;
    config.auth.demoPassword = demoPassword;
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    config.seedDemoData = false;
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    return c;
}

private Principal login(Container c, string user, string password, string tenant = "") {
    return c.authentication.login(user, password, tenant).principal;
}

private bool throws(E)(scope void delegate() dg) {
    try dg();
    catch (E) return true;
    return false;
}

private Json j(string text) {
    return parseJsonString(text);
}

private Json obj(Json[string] fields) {
    return Json(fields);
}

private string today(Container c) {
    return c.clock.nowIso()[0 .. 10];
}

/// A small plant: a location, a workshop (80 EUR/h), a pump installed there and a spare part.
private struct Plant {
    FunctionalLocation line;
    WorkCenter workshop;
    Equipment pump;
}

private Plant buildPlant(Container c, const ref Principal planner) {
    Plant p;
    p.line = c.useCase!FunctionalLocation.create(planner, j(`{"locationLabel":"HH-L1","name":"Bottling line 1"}`));
    p.workshop = c.useCase!WorkCenter.create(planner, j(`{"workCenterCode":"MECH","name":"Mechanics","hourlyRate":80}`));
    p.pump = c.useCase!Equipment.create(planner, obj(["equipmentNumber": Json("10000101"), "name": Json("Feed pump"),
        "functionalLocationId": Json(p.line.id), "workCenterId": Json(p.workshop.id), "criticality": Json("high")]));
    c.useCase!MaterialBOM.create(planner, obj(["equipmentId": Json(p.pump.id), "materialNumber": Json("SP-4711"),
        "name": Json("Seal kit")]));
    return p;
}

// Generic interactor: authorization, validation, unique keys, references, hierarchy, filters, tenant isolation
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", adminPassword);
    auto planner = login(c, "planner", demoPassword);
    auto supervisor = login(c, "supervisor", demoPassword);
    auto viewer = login(c, "viewer", demoPassword);

    auto locations = c.useCase!FunctionalLocation;
    auto plant = locations.create(planner, j(`{"locationLabel":"HH","name":"Hamburg plant","locationType":"plant"}`));
    assert(plant.id[0 .. 3] == "FL-" && plant.tenantId == defaultTenant && plant.createdBy == "planner");
    assert(plant.status == FunctionalLocationStatus.active);
    auto line = locations.create(planner, obj(["locationLabel": Json("HH-B1"), "name": Json("Line 1"),
        "parentLocationId": Json(plant.id)]));

    // viewers read but do not write
    assert(locations.list(viewer, ListQuery.init).total == 2);
    assert(throws!AccessDeniedException(() { locations.create(viewer, j(`{"locationLabel":"X","name":"X"}`)); }));

    // field validation collects all errors
    try {
        c.useCase!Equipment.create(planner, j(`{"currency":"euro","acquisitionValue":-1}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 4); // equipmentNumber, name, acquisitionValue range, currency code
    }

    // unique business keys, existing references, an acyclic hierarchy
    assert(throws!ConflictException(() { locations.create(planner, j(`{"locationLabel":"HH","name":"Twin"}`)); }));
    assert(throws!ValidationException(() {
        locations.create(planner, j(`{"locationLabel":"HH-L9","name":"Ghost","parentLocationId":"FL-NOPE"}`));
    }));
    assert(throws!ValidationException(() {
        locations.update(planner, plant.id, obj(["parentLocationId": Json(plant.id)]));
    }));
    assert(throws!ConflictException(() { locations.update(planner, plant.id, obj(["parentLocationId": Json(line.id)])); }));

    // decommissioning is a supervisor decision and final; nothing is installed at a decommissioned location
    auto old = locations.create(planner, j(`{"locationLabel":"HH-OLD","name":"Old hall"}`));
    assert(throws!AccessDeniedException(() { locations.update(planner, old.id, j(`{"status":"decommissioned"}`)); }));
    locations.update(supervisor, old.id, j(`{"status":"decommissioned"}`));
    assert(throws!ConflictException(() { locations.update(admin, old.id, j(`{"status":"active"}`)); }));
    assert(throws!ConflictException(() {
        c.useCase!Equipment.create(planner, obj(["equipmentNumber": Json("1"), "name": Json("Pump"),
            "functionalLocationId": Json(old.id)]));
    }));

    // spare parts: item numbers in steps of ten per equipment, unique per equipment, positive quantity
    auto p = buildPlant(c, planner);
    auto boms = c.useCase!MaterialBOM;
    auto second = boms.create(planner, obj(["equipmentId": Json(p.pump.id), "materialNumber": Json("SP-1"),
        "name": Json("Bearing"), "quantity": Json(2)]));
    assert(second.itemNumber == "0020");
    assert(throws!ConflictException(() {
        boms.create(planner, obj(["equipmentId": Json(p.pump.id), "itemNumber": Json("0010"),
            "materialNumber": Json("SP-2"), "name": Json("Filter")]));
    }));
    assert(throws!ValidationException(() {
        boms.create(planner, obj(["equipmentId": Json(p.pump.id), "materialNumber": Json("SP-3"), "name": Json("X"),
            "quantity": Json(0)]));
    }));

    // filters, search, paging
    ListQuery q;
    q.filters["parentLocationId"] = plant.id;
    assert(locations.list(planner, q).total == 1);
    q = ListQuery.init;
    q.search = "line";
    assert(locations.list(planner, q).total == 2);
    q = ListQuery.init;
    q.top = 1;
    assert(locations.list(planner, q).items.length == 1 && locations.list(planner, q).total == 4);

    // tenant isolation
    Principal foreign = admin;
    foreign.tenantId = "other-tenant";
    assert(locations.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { locations.get(foreign, plant.id); }));

    // overview tiles follow the launchpad order
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "functional-locations");
    assert(overview["tiles"].length == 8);
    assert(throws!AuthenticationException(() { Principal none; c.overview.overview(none); }));
}

// Corrective maintenance: notification → order → release → in progress (equipment down) → completion
// (notification completed, costs from the work center) → closing; history; decommissioning; cancellation
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician", demoPassword);
    auto planner = login(c, "planner", demoPassword);
    auto supervisor = login(c, "supervisor", demoPassword);
    auto viewer = login(c, "viewer", demoPassword);
    auto p = buildPlant(c, planner);
    immutable day = today(c);

    // a breakdown: number, reporter, location, malfunction start and required dates are derived
    auto notifications = c.useCase!MaintenanceNotification;
    auto n = notifications.create(technician, obj(["name": Json("Pump seized"), "notificationType": Json("breakdown"),
        "priority": Json("veryHigh"), "equipmentId": Json(p.pump.id)]));
    assert(n.notificationNumber == n.id && n.reportedBy == "technician" && n.breakdown);
    assert(n.functionalLocationId == p.line.id && n.malfunctionStart.length);
    assert(n.requiredStartDate == day && n.requiredEndDate == MaintenanceCalendar.addDays(day, 1));
    assert(n.status == NotificationStatus.outstanding);
    assert(throws!ValidationException(() { notifications.create(technician, j(`{"name":"Somewhere"}`)); }));

    // order from the notification: emergency order with object, work center and dates
    assert(throws!AccessDeniedException(() { c.maintenance.createOrderFromNotification(viewer, n.id, Json.emptyObject); }));
    auto order = c.maintenance.createOrderFromNotification(technician, n.id, Json.emptyObject);
    assert(order.orderType == OrderType.emergency && order.priority == Priority.veryHigh);
    assert(order.equipmentId == p.pump.id && order.functionalLocationId == p.line.id);
    assert(order.workCenterId == p.workshop.id && order.notificationId == n.id && order.orderNumber == order.id);
    assert(order.plannedStartDate == day && order.status == OrderStatus.created);
    n = notifications.get(viewer, n.id);
    assert(n.status == NotificationStatus.inProcess && n.orderId == order.id);
    assert(throws!ConflictException(() { c.maintenance.createOrderFromNotification(technician, n.id, Json.emptyObject); }));

    // the cost estimate follows the planned hours; the release needs Approve
    auto orders = c.useCase!MaintenanceOrder;
    order = orders.update(planner, order.id, j(`{"plannedHours":5}`));
    assert(order.estimatedCost == 400);
    assert(throws!AccessDeniedException(() { orders.update(technician, order.id, j(`{"status":"released"}`)); }));
    assert(throws!ConflictException(() { orders.update(supervisor, order.id, j(`{"status":"completed"}`)); }));
    order = orders.update(supervisor, order.id, j(`{"status":"released"}`));
    assert(order.releasedBy == "supervisor" && order.releasedAt.length);

    // work starts: the equipment is down; the notification cannot be completed while the order is open
    order = orders.update(technician, order.id, j(`{"status":"inProgress"}`));
    assert(order.actualStartDate == day);
    assert(c.useCase!Equipment.get(viewer, p.pump.id).status == EquipmentStatus.inMaintenance);
    assert(throws!ConflictException(() { notifications.update(technician, n.id, j(`{"status":"completed"}`)); }));

    // technical completion: actual cost, equipment back in operation, notification completed
    order = orders.update(technician, order.id, j(`{"status":"completed","actualHours":4,"notes":"Seal replaced"}`));
    assert(order.actualCost == 320 && order.actualEndDate == day);
    assert(order.completedBy == "technician" && order.completedAt.length);
    assert(c.useCase!Equipment.get(viewer, p.pump.id).status == EquipmentStatus.active);
    n = notifications.get(viewer, n.id);
    assert(n.status == NotificationStatus.completed && n.malfunctionEnd.length);

    // closing needs Approve; closed orders are sealed
    assert(throws!AccessDeniedException(() { orders.update(technician, order.id, j(`{"status":"closed"}`)); }));
    orders.update(supervisor, order.id, j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { orders.update(supervisor, order.id, j(`{"notes":"late"}`)); }));

    // equipment history
    auto h = c.maintenance.equipmentHistory(viewer, p.pump.id);
    assert(h["openOrders"].get!long == 0 && h["breakdowns"].get!long == 1);
    assert(h["orders"].length == 1 && h["notifications"].length == 1 && h["spareParts"].length == 1);
    assert(throws!NotFoundException(() { c.maintenance.equipmentHistory(viewer, "EQ-NOPE"); }));

    // a cancelled order hands its notification back to planning
    auto n2 = notifications.create(technician, obj(["name": Json("Noise"), "equipmentId": Json(p.pump.id)]));
    auto o2 = c.maintenance.createOrderFromNotification(technician, n2.id, Json.emptyObject);
    assert(o2.orderType == OrderType.corrective);
    orders.update(planner, o2.id, j(`{"status":"cancelled"}`));
    n2 = notifications.get(viewer, n2.id);
    assert(n2.status == NotificationStatus.outstanding && n2.orderId == "");

    // a release needs a work center
    auto loose = orders.create(planner, obj(["name": Json("Check line"), "functionalLocationId": Json(p.line.id)]));
    assert(loose.workCenterId == "");
    try {
        orders.update(supervisor, loose.id, j(`{"status":"released"}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors[0].field == "workCenterId");
    }

    // decommissioning waits for open orders; decommissioned equipment takes no new notifications
    auto o3 = orders.create(planner, obj(["name": Json("Inspect"), "equipmentId": Json(p.pump.id)]));
    assert(throws!ConflictException(() {
        c.useCase!Equipment.update(supervisor, p.pump.id, j(`{"status":"decommissioned"}`));
    }));
    orders.update(planner, o3.id, j(`{"status":"cancelled"}`));
    c.useCase!Equipment.update(supervisor, p.pump.id, j(`{"status":"decommissioned"}`));
    assert(throws!ConflictException(() {
        notifications.create(technician, obj(["name": Json("Again"), "equipmentId": Json(p.pump.id)]));
    }));
}

// Preventive maintenance: plan scheduling, idempotency per due date, call horizon, completed plans
unittest {
    auto c = testContainer();
    auto planner = login(c, "planner", demoPassword);
    auto supervisor = login(c, "supervisor", demoPassword);
    auto viewer = login(c, "viewer", demoPassword);
    auto p = buildPlant(c, planner);
    immutable day = today(c);

    auto plans = c.useCase!MaintenancePlan;
    auto plan = plans.create(planner, j(`{"name":"Monthly pump check","cycleLength":1,"cycleUnit":"months"}`));
    assert(plan.planNumber == plan.id && plan.startDate == day && plan.nextDueDate == day && plan.callCount == 0);
    auto item = c.useCase!MaintenanceItem.create(planner, obj(["name": Json("Pump"), "maintenancePlanId": Json(plan.id),
        "equipmentId": Json(p.pump.id), "orderType": Json("inspection"), "plannedHours": Json(2)]));
    assert(item.workCenterId == p.workshop.id && item.functionalLocationId == p.line.id);

    assert(throws!AccessDeniedException(() { c.maintenance.schedulePlan(viewer, plan.id); }));
    auto created = c.maintenance.schedulePlan(planner, plan.id);
    assert(created.length == 1);
    assert(created[0].orderType == OrderType.inspection && created[0].plannedStartDate == day);
    assert(created[0].maintenancePlanId == plan.id && created[0].workCenterId == p.workshop.id);
    assert(created[0].estimatedCost == 160);
    plan = plans.get(viewer, plan.id);
    assert(plan.lastCallDate == day && plan.callCount == 1);
    assert(plan.nextDueDate == MaintenanceCalendar.addCycle(day, 1, CycleUnit.months));

    // scheduling counters are system fields; the same due date does not produce a second order
    plan = plans.update(planner, plan.id, obj(["nextDueDate": Json(day), "callCount": Json(99)]));
    assert(plan.callCount == 1);
    assert(c.maintenance.schedulePlan(planner, plan.id).length == 0);

    // plans without items and counter-based plans are not scheduled by date
    auto empty = plans.create(planner, j(`{"name":"Empty","cycleUnit":"weeks"}`));
    assert(throws!ConflictException(() { c.maintenance.schedulePlan(planner, empty.id); }));
    auto hours = plans.create(planner, j(`{"name":"500 h service","cycleLength":500,"cycleUnit":"operatingHours"}`));
    assert(throws!ConflictException(() { c.maintenance.schedulePlan(planner, hours.id); }));

    // the scheduling run takes every plan due within its call horizon once
    auto weekly = plans.create(planner, obj(["name": Json("Weekly lubrication"), "cycleUnit": Json("weeks"),
        "leadTimeDays": Json(3), "startDate": Json(MaintenanceCalendar.addDays(day, 2))]));
    c.useCase!MaintenanceItem.create(planner, obj(["name": Json("Lube"), "maintenancePlanId": Json(weekly.id),
        "equipmentId": Json(p.pump.id)]));
    auto run = c.maintenance.scheduleDuePlans(planner);
    assert(run["plans"].get!long == 1 && run["orders"].length == 1);
    assert(plans.get(viewer, weekly.id).nextDueDate == MaintenanceCalendar.addDays(day, 9));
    assert(c.maintenance.scheduleDuePlans(planner)["plans"].get!long == 0);

    // completing a plan is a supervisor decision; completed plans take no new items
    assert(throws!AccessDeniedException(() { plans.update(planner, weekly.id, j(`{"status":"completed"}`)); }));
    plans.update(supervisor, weekly.id, j(`{"status":"completed"}`));
    assert(throws!ConflictException(() {
        c.useCase!MaintenanceItem.create(planner, obj(["name": Json("Late"), "maintenancePlanId": Json(weekly.id),
            "equipmentId": Json(p.pump.id)]));
    }));
}

// Overview, header notifications, central search and self-service profile
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician", demoPassword);
    auto planner = login(c, "planner", demoPassword);
    auto viewer = login(c, "viewer", demoPassword);
    auto p = buildPlant(c, planner);
    immutable day = today(c);

    c.useCase!MaintenanceNotification.create(technician, obj(["name": Json("Pump stopped"),
        "notificationType": Json("breakdown"), "priority": Json("veryHigh"), "equipmentId": Json(p.pump.id)]));
    c.useCase!MaintenanceOrder.create(planner, obj(["name": Json("Late inspection"), "equipmentId": Json(p.pump.id),
        "plannedStartDate": Json(MaintenanceCalendar.addDays(day, -3))]));

    auto o = c.overview.overview(viewer);
    assert(o["alerts"]["openBreakdowns"].get!long == 1);
    assert(o["alerts"]["urgentNotifications"].get!long == 1);
    assert(o["alerts"]["overdueOrders"].get!long == 1);
    assert(o["alerts"]["ordersToRelease"].get!long == 1);
    assert(o["performance"]["openOrders"].get!long == 1 && o["performance"]["equipmentCount"].get!long == 1);
    assert(o["orders"].length == 1 && o["orders"][0]["overdue"].get!bool);

    auto n = c.overview.notifications(viewer);
    assert(n["items"][0]["key"].get!string == "openBreakdowns");      // errors first
    assert(n["total"].get!long == 4);
    foreach (item; n["items"].byValue)
        assert(item["severity"].get!string != "Information");

    auto r = c.search.search(viewer, "pump", 5);
    string[] sets;
    foreach (g; r["groups"].byValue) sets ~= g["entitySet"].get!string;
    assert(sets.canFind("equipment") && sets.canFind("maintenance-notifications"));
    assert(c.search.search(viewer, "   ", 5)["groups"].length == 0);
    assert(throws!AuthenticationException(() { Principal none; c.search.search(none, "pump", 5); }));

    User u;
    assert(c.authentication.updateProfile(planner, " Pia Planner ", "pia@example.com", "de", u));
    assert(u.displayName == "Pia Planner" && u.email == "pia@example.com" && u.language == "de" && u.passwordHash is null);
    try {
        c.authentication.updateProfile(planner, "", "not-an-email", "xx", u);
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 3);
    }
    assert(c.authentication.refresh(planner).principal.displayName == "Pia Planner");
}

// Authentication lockout, token revocation, IAM guards, password change
unittest {
    auto c = testContainer();

    foreach (i; 0 .. 5)
        assert(throws!AuthenticationException(() { c.authentication.login("viewer", "wrong-password"); }));
    assert(throws!AccountLockedException(() { c.authentication.login("viewer", demoPassword); }));
    assert(throws!AuthenticationException(() { c.authentication.login("nobody", "whatever"); }));

    auto admin = login(c, "admin", adminPassword);
    User viewer;
    assert(c.users.tryFindByUsername(defaultTenant, "viewer", viewer));
    c.iam.update(admin, viewer.id, j(`{"unlock":true}`));
    auto result = c.authentication.login("viewer", demoPassword);
    auto principal = c.tokens.verify(result.token.token);
    assert(principal.username == "viewer" && principal.has(Scope.Display) && !principal.has(Scope.Edit));
    c.authentication.logout(principal);
    assert(throws!AuthenticationException(() { c.tokens.verify(result.token.token); }));

    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"weak","password":"short","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"planner","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Buyer"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto lead = c.iam.create(admin, j(`{"username":"lead","password":"Maintenance12345",
        "roles":["MaintenancePlanner","MaintenanceSupervisor"]}`));
    assert(c.iam.list(admin).length == 6);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    auto leadPrincipal = login(c, "lead", "Maintenance12345");
    assert(leadPrincipal.has(Scope.Approve) && !leadPrincipal.has(Scope.Admin));
    auto other = c.authentication.login("lead", "Maintenance12345");
    auto changed = c.authentication.changePassword(leadPrincipal, "Maintenance12345", "NewSecret98765");
    assert(throws!AuthenticationException(() { c.authentication.authenticate(other.token.token); }));   // signed out
    assert(c.authentication.authenticate(changed.token.token).username == "lead");                      // goes on
    assert(login(c, "lead", "NewSecret98765").username == "lead");
    assert(lead.roles == ["MaintenancePlanner", "MaintenanceSupervisor"]);
}

// Multi-tenancy: onboarding, sign-in with tenant, isolation, platform privileges, suspension, offboarding, SaaS
unittest {
    auto c = testContainer();
    auto platform = login(c, "admin", adminPassword);
    assert(platform.has(Scope.Platform));
    assert(c.tenants.list(platform).length == 1);   // the provider tenant

    // onboarding validates key, name and the first administrator
    assert(throws!ValidationException(() {
        c.tenants.create(platform, j(`{"id":"Bad Key!","name":"","adminPassword":"x"}`));
    }));
    auto acme = c.tenants.create(platform, j(`{"id":"acme","name":"ACME Corp","contactEmail":"it@acme.example",
        "adminUsername":"admin","adminPassword":"AcmeChief12345"}`));
    assert(acme.subdomain == "acme" && acme.status == TenantStatus.active);
    assert(throws!ValidationException(() {
        c.tenants.create(platform, j(`{"id":"acme","name":"Twin","adminPassword":"AcmeChief12345"}`));
    }));

    // the same username in two tenants needs the tenant at sign-in
    assert(throws!AuthenticationException(() { c.authentication.login("admin", "AcmeChief12345"); }));
    auto acmeAdmin = login(c, "admin", "AcmeChief12345", "acme");
    assert(acmeAdmin.tenantId == "acme" && acmeAdmin.has(Scope.Admin) && !acmeAdmin.has(Scope.Platform));
    assert(throws!AccessDeniedException(() { c.tenants.list(acmeAdmin); }));

    // tenant administrators manage their own users, but never platform roles
    c.iam.create(acmeAdmin, j(`{"username":"planner","password":"AcmeWorker12345","roles":["MaintenancePlanner"]}`));
    assert(throws!ValidationException(() {
        c.iam.create(acmeAdmin, j(`{"username":"root","password":"AcmeSecret12345","roles":["PlatformAdministrator"]}`));
    }));
    assert(c.iam.list(acmeAdmin).length == 2 && c.tenants.userCount("acme") == 2);

    // provider-tenant administrators cannot touch platform accounts or grant platform roles
    c.iam.create(platform, j(`{"username":"ops","password":"Control123456x","roles":["Administrator"]}`));
    auto ops = login(c, "ops", "Control123456x", defaultTenant);
    assert(throws!AccessDeniedException(() { c.iam.update(ops, platform.userId, j(`{"password":"Takeover12345"}`)); }));
    assert(throws!AccessDeniedException(() {
        c.iam.create(ops, j(`{"username":"root","password":"Secret12345678","roles":["PlatformAdministrator"]}`));
    }));

    // business data is isolated: the same keys exist side by side
    auto acmePlanner = login(c, "planner", "AcmeWorker12345", "acme");
    c.useCase!FunctionalLocation.create(acmePlanner, j(`{"locationLabel":"HH","name":"ACME plant"}`));
    auto providerPlanner = login(c, "planner", demoPassword, defaultTenant);
    c.useCase!FunctionalLocation.create(providerPlanner, j(`{"locationLabel":"HH","name":"Provider plant"}`));
    assert(c.useCase!FunctionalLocation.list(acmePlanner, ListQuery.init).total == 1);

    // suspension: not for the provider; blocks sign-in and refresh; offboarding only when suspended
    assert(throws!ConflictException(() { c.tenants.update(platform, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(throws!ConflictException(() { c.tenants.remove(platform, "acme"); }));
    c.tenants.update(platform, "acme", j(`{"status":"suspended"}`));
    assert(!c.tenants.isActive("acme"));
    assert(throws!AuthenticationException(() { c.authentication.login("planner", "AcmeWorker12345", "acme"); }));
    assert(throws!AuthenticationException(() { c.authentication.refresh(acmePlanner); }));
    assert(c.tenants.remove(platform, "acme") >= 3);      // location and two users
    assert(c.users.findAll("acme").length == 0 && c.tenants.list(platform).length == 1);

    // SaaS provisioning is idempotent; unsubscribing removes the tenant
    auto sub = c.tenants.subscribe(platform, "3f6c2d1e-consumer", "consumer", "");
    assert(sub.name == "consumer" && sub.source == "subscription");
    c.tenants.subscribe(platform, "3f6c2d1e-consumer", "consumer", "Consumer Inc");
    assert(c.tenants.list(platform).length == 2 && c.tenants.nameOf("3f6c2d1e-consumer") == "Consumer Inc");
    c.tenants.unsubscribe(platform, "3f6c2d1e-consumer");
    assert(c.tenants.list(platform).length == 1);
    assert(throws!ConflictException(() { c.tenants.unsubscribe(platform, defaultTenant); }));
}

// Demo seed data loads and is consistent (all references resolve, all rules pass)
unittest {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = adminPassword;
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    seedDemoData(c, "data/seed/demo.json");
    auto admin = login(c, "admin", adminPassword);
    assert(c.useCase!FunctionalLocation.list(admin, ListQuery.init).total == 7);
    assert(c.useCase!Equipment.list(admin, ListQuery.init).total == 8);
    assert(c.useCase!MaintenanceOrder.list(admin, ListQuery.init).total == 8);
    assert(c.useCase!MaintenancePlan.list(admin, ListQuery.init).total == 4);

    static foreach (T; BusinessEntities) {{
        auto uc = c.useCase!T;
        foreach (item; uc.list(admin, ListQuery.init).items) {
            auto errors = validateEntity(item);
            assert(errors.length == 0, T.stringof ~ " " ~ item.id ~ " invalid");
            // re-saving every object passes the reference checks and the cross-aggregate rules and changes nothing
            auto saved = uc.update(admin, item.id, Json.emptyObject);
            saved.modifiedAt = item.modifiedAt;
            saved.modifiedBy = item.modifiedBy;
            assert(saved == item, T.stringof ~ " " ~ item.id ~ " changed on re-save");
        }
    }}

    // date-independent exceptions of the demo data
    auto o = c.overview.overview(admin);
    assert(o["alerts"]["openBreakdowns"].get!long == 1);
    assert(o["alerts"]["ordersToRelease"].get!long == 2);
    assert(o["alerts"]["ordersToClose"].get!long == 1);
    assert(o["alerts"]["equipmentInMaintenance"].get!long == 1);
    assert(o["performance"]["openOrders"].get!long == 5);

    // the leaking pump becomes a corrective order of the mechanical workshop
    auto order = c.maintenance.createOrderFromNotification(admin, "MN-1002", Json.emptyObject);
    assert(order.orderType == OrderType.corrective && order.priority == Priority.high && order.workCenterId == "WC-MECH");
    auto history = c.maintenance.equipmentHistory(admin, "EQ-P101");
    assert(history["spareParts"].length == 3 && history["breakdowns"].get!long == 1 && history["mttrHours"].get!double == 4);
}

// Access tokens follow the user record: role changes, deactivation and password resets take effect at once
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", adminPassword);
    auto token = c.authentication.login("planner", demoPassword).token.token;
    auto planner = c.authentication.authenticate(token);
    assert(planner.has(Scope.Edit) && !planner.has(Scope.Approve));

    c.iam.update(admin, planner.userId, j(`{"roles":["Viewer"]}`));
    assert(!c.authentication.authenticate(token).has(Scope.Edit));
    c.iam.update(admin, planner.userId, j(`{"active":false}`));
    assert(throws!AuthenticationException(() { c.authentication.authenticate(token); }));
    c.iam.update(admin, planner.userId, j(`{"active":true}`));
    assert(c.authentication.authenticate(token).username == "planner");

    // a rejected change has no side effects, a password reset ends all sessions
    assert(throws!ValidationException(() { c.iam.update(admin, planner.userId, j(`{"password":"short"}`)); }));
    assert(c.authentication.authenticate(token).username == "planner");
    c.iam.update(admin, planner.userId, j(`{"password":"Replaced12345"}`));
    assert(throws!AuthenticationException(() { c.authentication.authenticate(token); }));
    assert(login(c, "planner", "Replaced12345").username == "planner");
}

// Sign-in protection per address, renewal of weak hashes, user data validation, audit log visibility
unittest {
    auto c = testContainer();
    foreach (i; 0 .. 40)
        assert(login(c, "viewer", demoPassword).username == "viewer");   // successful sign-ins do not count
    foreach (i; 0 .. 30)
        assert(throws!AuthenticationException(() { c.authentication.login("ghost", "Whatever12345", "", "10.0.0.1"); }));
    assert(throws!RateLimitException(() { c.authentication.login("viewer", demoPassword, "", "10.0.0.1"); }));
    assert(c.authentication.login("viewer", demoPassword, "", "10.0.0.2").user.username == "viewer");

    User viewer;
    assert(c.users.tryFindByUsername(defaultTenant, "viewer", viewer));
    viewer.passwordHash = new Pbkdf2PasswordHasher(10).hash(demoPassword);
    c.users.save(viewer);
    login(c, "viewer", demoPassword);
    assert(c.users.tryFindById(viewer.id, viewer) && !c.hasher.needsRehash(viewer.passwordHash));

    auto admin = login(c, "admin", adminPassword);
    foreach (bad; [`"username":"With Space"`, `"username":"okname","email":"nope"`, `"username":"okname","language":"xx"`])
        assert(throws!ValidationException(() {
            c.iam.create(admin, j(`{` ~ bad ~ `,"password":"Another12345","roles":["Viewer"]}`));
        }), bad);
    assert(c.iam.create(admin, j(`{"username":"hanako","language":"ja","password":"Another12345","roles":["Viewer"]}`))
        .language == "ja");

    // names typed by unknown users may belong to other tenants: only the platform administrator sees them
    c.iam.create(admin, j(`{"username":"ops","password":"Control123456x","roles":["Administrator"]}`));
    auto ops = login(c, "ops", "Control123456x");
    assert(c.iam.auditTrail(admin, 500).canFind!(e => e.actor == "ghost"));
    assert(!c.iam.auditTrail(ops, 500).canFind!(e => e.actor == "ghost"));
}
