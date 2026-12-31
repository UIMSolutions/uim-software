/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique numbers, lifecycle
/// rules and release locks, the location hierarchy, FMEA risk priority, assessments with approval and their roll-up
/// to the equipment (criticality, risk score), condition monitoring, risk profile, installed equipment and risk
/// matrix, overdue monitoring, notifications, central search, the overview, authentication with tenants and lockout,
/// user and role management, multi-tenancy (isolation, onboarding, suspension) and the file storage.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.asset_strategy_performance;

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

/// Moves an instruction through review into release (manager).
private Instruction release(Container c, const ref Principal manager, string id) {
    c.useCase!Instruction.update(manager, id, j(`{"status":"inReview"}`));
    return c.useCase!Instruction.update(manager, id, j(`{"status":"released"}`));
}

/// A small plant: site FL-1 with area FL-2, a published pump model and the active feed pump EQ-1 in FL-2.
private void plant(Container c, const ref Principal engineer, const ref Principal manager) {
    c.useCase!Location.create(engineer, j(`{"id":"FL-1","locationNumber":"PLANT-HH","name":"Hamburg plant","locationType":"site"}`));
    c.useCase!Location.create(engineer, j(`{"id":"FL-2","locationNumber":"PLANT-HH-BLR","name":"Boiler house","parentLocationId":"FL-1"}`));
    c.useCase!Model.create(engineer, j(`{"id":"MOD-1","modelNumber":"CP-80","name":"Centrifugal pump 80","manufacturer":"Pumpwerk",
        "category":"rotating","supportedIndicators":"vibration, temperature"}`));
    c.useCase!Model.update(manager, "MOD-1", j(`{"status":"published"}`));
    c.useCase!Equipment.create(engineer, j(`{"id":"EQ-1","equipmentNumber":"P-101","name":"Feed pump","modelId":"MOD-1",
        "locationId":"FL-2","serialNumber":"SN-4711","status":"active"}`));
}

// Generic interactor: authorization per scope, validation, unique numbers, lifecycle, approvals and release locks
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    plant(c, engineer, manager);

    auto equipment = c.useCase!Equipment;
    auto e = equipment.get(viewer, "EQ-1");
    assert(e.tenantId == defaultTenant && e.createdBy == "engineer" && e.status == EquipmentStatus.active);
    assert(e.manufacturer == "Pumpwerk");                                           // from the model
    auto auto_ = equipment.create(engineer, j(`{"name":"No number","locationId":"FL-1"}`));
    assert(auto_.equipmentNumber == auto_.id && auto_.id[0 .. 3] == "EQ-");
    assert(auto_.status == EquipmentStatus.planned && auto_.criticality == Criticality.unassessed);

    // viewers and technicians read but do not maintain the asset register
    assert(equipment.list(viewer, ListQuery.init).total == 2);
    assert(throws!AccessDeniedException(() { equipment.create(viewer, j(`{"name":"X","locationId":"FL-1"}`)); }));
    assert(throws!AccessDeniedException(() { equipment.create(technician, j(`{"name":"X","locationId":"FL-1"}`)); }));
    // numbers, serial numbers and keys are unique, keys are checked, values validated, references must exist
    assert(throws!ConflictException(() { equipment.create(engineer, j(`{"equipmentNumber":"P-101","name":"X","locationId":"FL-1"}`)); }));
    assert(throws!ConflictException(() { equipment.create(engineer, j(`{"serialNumber":"SN-4711","name":"X","locationId":"FL-1"}`)); }));
    assert(throws!ConflictException(() { equipment.create(engineer, j(`{"id":"EQ-1","name":"X","locationId":"FL-1"}`)); }));
    assert(throws!ValidationException(() { equipment.create(engineer, j(`{"id":"a/b","name":"X","locationId":"FL-1"}`)); }));
    assert(throws!ValidationException(() { equipment.create(engineer, j(`{"name":"X","locationId":"FL-9"}`)); }));
    assert(throws!ValidationException(() { equipment.create(engineer, j(`{"name":"X","locationId":"FL-1",
        "installationDate":"2026-12-09","commissioningDate":"2026-12-01"}`)); }));
    assert(throws!ValidationException(() { equipment.create(engineer, j(`{"name":"X","locationId":"FL-1","maintenanceIntervalDays":-3}`)); }));
    // system values are never taken from clients
    auto forged = equipment.create(engineer, j(`{"name":"Forged","locationId":"FL-1","criticality":"high","riskScore":25}`));
    assert(forged.criticality == Criticality.unassessed && forged.riskScore == 0);

    // lifecycle: no skipping, decommissioning is a decision and seals the equipment
    assert(throws!ConflictException(() { equipment.update(engineer, auto_.id, j(`{"status":"standby"}`)); }));
    equipment.update(engineer, auto_.id, j(`{"status":"active"}`));
    assert(throws!AccessDeniedException(() { equipment.update(engineer, auto_.id, j(`{"status":"decommissioned"}`)); }));
    equipment.update(manager, auto_.id, j(`{"status":"decommissioned"}`));
    assert(throws!ConflictException(() { equipment.update(manager, auto_.id, j(`{"name":"revived"}`)); }));
    // decommissioned equipment takes no new objects
    assert(throws!ValidationException(() { c.useCase!Indicator.create(technician, j(`{"name":"T","unit":"°C","equipmentId":"` ~ auto_.id ~ `"}`)); }));
    // a new object cannot start published without the Approve scope; models in use are kept
    assert(throws!AccessDeniedException(() { c.useCase!Model.create(engineer, j(`{"name":"X","manufacturer":"Y","status":"published"}`)); }));
    assert(throws!ConflictException(() { c.useCase!Model.remove(engineer, "MOD-1"); }));
    // obsolete models are not assigned to equipment; a published model is reworked only by the manager
    assert(throws!AccessDeniedException(() { c.useCase!Model.update(engineer, "MOD-1", j(`{"status":"draft"}`)); }));
    c.useCase!Model.create(engineer, j(`{"id":"MOD-OLD","name":"Old pump","manufacturer":"Y"}`));
    c.useCase!Model.update(manager, "MOD-OLD", j(`{"status":"obsolete"}`));
    assert(throws!ValidationException(() { equipment.update(engineer, "EQ-1", j(`{"modelId":"MOD-OLD"}`)); }));

    // Approve without Edit may decide but not edit: covered by the policy; Display is needed to read
    Principal nobody;
    nobody.userId = "x";
    nobody.tenantId = defaultTenant;
    assert(throws!AccessDeniedException(() { equipment.list(nobody, ListQuery.init); }));
}

// Location hierarchy, maintenance schedule, counters of locations and models
unittest {
    auto c = testContainer();
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    plant(c, engineer, manager);
    auto locations = c.useCase!Location;

    // levels and no cycles
    auto pumpRoom = locations.create(engineer, j(`{"id":"FL-3","name":"Pump room","parentLocationId":"FL-2"}`));
    assert(pumpRoom.level == 2 && locations.get(engineer, "FL-1").level == 0);
    assert(throws!ValidationException(() { locations.update(engineer, "FL-1", j(`{"parentLocationId":"FL-3"}`)); }));
    assert(throws!ValidationException(() { locations.update(engineer, "FL-1", j(`{"parentLocationId":"FL-1"}`)); }));
    assert(throws!ValidationException(() { locations.create(engineer, j(`{"name":"X","latitude":91}`)); }));

    // equipment counts roll up to the location and the model
    assert(locations.get(engineer, "FL-2").equipmentCount == 1 && c.useCase!Model.get(engineer, "MOD-1").equipmentCount == 1);
    c.useCase!Equipment.update(engineer, "EQ-1", j(`{"locationId":"FL-3"}`));
    assert(locations.get(engineer, "FL-2").equipmentCount == 0 && locations.get(engineer, "FL-3").equipmentCount == 1);

    // a location with equipment in service is not decommissioned; one without may be (by the manager)
    assert(throws!ConflictException(() { locations.update(manager, "FL-3", j(`{"status":"decommissioned"}`)); }));
    locations.create(engineer, j(`{"id":"FL-9","name":"Old yard"}`));
    locations.update(manager, "FL-9", j(`{"status":"decommissioned"}`));
    assert(throws!ValidationException(() { c.useCase!Equipment.update(engineer, "EQ-1", j(`{"locationId":"FL-9"}`)); }));

    // the next maintenance follows from the last one and the interval; overdue equipment is flagged
    auto e = c.useCase!Equipment.update(engineer, "EQ-1", j(`{"lastMaintenanceDate":"2026-01-10","maintenanceIntervalDays":90}`));
    assert(e.nextMaintenanceDate == "2026-04-10" && e.maintenanceOverdue);
    e = c.useCase!Equipment.update(engineer, "EQ-1", j(`{"nextMaintenanceDate":"2099-01-01"}`));    // explicit date wins
    assert(e.nextMaintenanceDate == "2099-01-01" && !e.maintenanceOverdue);
    e = c.useCase!Equipment.update(engineer, "EQ-1", j(`{"maintenanceStrategy":"runToFailure","nextMaintenanceDate":"2026-02-01"}`));
    assert(!e.maintenanceOverdue);

    // installed equipment below a location, along the hierarchy
    auto x = c.operations.locationEquipment(engineer, "FL-1");
    assert(x["count"].get!long == 1 && x["entries"][0]["depth"].get!long == 2 && x["entries"][0]["locationId"].get!string == "FL-3");
}

// FMEA: risk priority, risk level, workflow decisions, roll-up to the equipment, instructions mitigating failure modes
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    plant(c, engineer, manager);
    auto modes = c.useCase!FailureMode;

    // technicians report failure modes; RPN and risk level are derived; equipment or model is required
    assert(throws!ValidationException(() { modes.create(technician, j(`{"name":"X"}`)); }));
    auto f = modes.create(technician, j(`{"id":"FM-1","name":"Mechanical seal leakage","equipmentId":"EQ-1","category":"wear",
        "severity":7,"occurrence":6,"detection":5,"assignedTo":"engineer"}`));
    assert(f.riskPriorityNumber == 210 && f.riskLevel == RiskLevel.high && f.modelId == "MOD-1");
    assert(notified(c, engineer, "notification.failureMode.highRisk"));
    assert(notified(c, engineer, "notification.failureMode.assigned"));
    auto e = c.useCase!Equipment.get(engineer, "EQ-1");
    assert(e.openFailureModes == 1 && e.highestRpn == 210);

    // the failing function must belong to the same equipment
    c.useCase!Equipment.create(engineer, j(`{"id":"EQ-2","name":"Standby pump","locationId":"FL-2"}`));
    auto fn = c.useCase!Function.create(engineer, j(`{"name":"Deliver feed water","equipmentId":"EQ-2"}`));
    assert(throws!ValidationException(() { modes.update(technician, "FM-1", j(`{"functionId":"` ~ fn.id ~ `"}`)); }));

    // planning a mitigation needs its description; closing needs Edit; accepting a risk needs Approve
    assert(throws!ValidationException(() { modes.update(technician, "FM-1", j(`{"status":"mitigationPlanned"}`)); }));
    modes.update(technician, "FM-1", j(`{"status":"mitigationPlanned","mitigation":"Install double seal","dueDate":"2026-01-31"}`));
    assert(modes.get(engineer, "FM-1").overdue);
    assert(throws!AccessDeniedException(() { modes.update(technician, "FM-1", j(`{"status":"accepted"}`)); }));
    modes.update(technician, "FM-1", j(`{"status":"mitigated"}`));
    e = c.useCase!Equipment.get(engineer, "EQ-1");
    assert(e.openFailureModes == 0 && e.highestRpn == 0);
    assert(throws!AccessDeniedException(() { modes.update(technician, "FM-1", j(`{"status":"closed"}`)); }));
    modes.update(engineer, "FM-1", j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { modes.update(manager, "FM-1", j(`{"name":"reopened"}`)); }));

    auto g = modes.create(technician, j(`{"id":"FM-2","name":"Cavitation","equipmentId":"EQ-1","severity":9,"occurrence":2,"detection":2}`));
    assert(g.riskLevel == RiskLevel.critical && g.riskPriorityNumber == 36);        // hazardous severity
    g = modes.update(manager, "FM-2", j(`{"status":"accepted"}`));
    assert(g.decidedBy == "manager");
    assert(notified(c, technician, "notification.failureMode.accepted"));
    assert(throws!AccessDeniedException(() { modes.update(engineer, "FM-2", j(`{"status":"analyzed"}`)); }));

    // instructions: equipment or model, steps counted, released only with steps, locked when released, revised
    auto instructions = c.useCase!Instruction;
    assert(throws!ValidationException(() { instructions.create(engineer, j(`{"name":"X"}`)); }));
    assert(throws!ValidationException(() { instructions.create(engineer, j(`{"name":"X","equipmentId":"EQ-2","failureModeId":"FM-2"}`)); }));
    auto i = instructions.create(engineer, j(`{"id":"INS-1","instructionNumber":"MI-100","name":"Seal inspection","equipmentId":"EQ-1",
        "failureModeId":"FM-2","intervalDays":30}`));
    assert(i.stepCount == 0 && i.revision == "A");
    instructions.update(engineer, "INS-1", j(`{"status":"inReview"}`));
    assert(throws!ValidationException(() { instructions.update(manager, "INS-1", j(`{"status":"released"}`)); }));
    instructions.update(manager, "INS-1", j(`{"status":"draft"}`));
    instructions.update(engineer, "INS-1", j(`{"steps":"Lock out pump\nCheck seal for leakage; Record findings"}`));
    i = release(c, manager, "INS-1");
    assert(i.stepCount == 3 && i.releasedBy == "manager" && i.releasedAt.length);
    assert(throws!ConflictException(() { instructions.update(engineer, "INS-1", j(`{"name":"changed"}`)); }));
    assert(throws!AccessDeniedException(() { instructions.update(engineer, "INS-1", j(`{"status":"inReview"}`)); }));
    i = instructions.update(manager, "INS-1", j(`{"status":"inReview"}`));
    assert(i.revision == "B" && i.status == ReleaseStatus.inReview);
    // failure modes referenced by instructions are kept
    assert(throws!ConflictException(() { modes.remove(engineer, "FM-2"); }));
    assert(throws!AccessDeniedException(() { modes.remove(technician, "FM-2"); }));
}

// Assessments: score and criticality, approval rolls up to the equipment and archives the predecessor; risk matrix
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    plant(c, engineer, manager);
    auto assessments = c.useCase!Assessment;

    auto a = assessments.create(technician, j(`{"id":"ASM-1","name":"Criticality 2026","equipmentId":"EQ-1",
        "likelihood":4,"safetyImpact":2,"environmentalImpact":1,"productionImpact":4,"costImpact":3}`));
    assert(a.consequence == 4 && a.score == 16 && a.riskLevel == RiskLevel.critical && a.criticality == Criticality.high);
    assert(a.assessedBy == "Tom Maintenance Technician" && a.assessmentDate.length == 10);
    // completed with findings; approving is a decision and needs a review date
    assert(throws!ValidationException(() { assessments.update(technician, "ASM-1", j(`{"status":"completed"}`)); }));
    assessments.update(technician, "ASM-1", j(`{"status":"completed","findings":"Single feed pump, no redundancy"}`));
    assert(notified(c, manager, "notification.assessment.completed"));
    assert(throws!AccessDeniedException(() { assessments.update(technician, "ASM-1", j(`{"status":"approved"}`)); }));
    assert(throws!ValidationException(() { assessments.update(manager, "ASM-1", j(`{"status":"approved"}`)); }));
    a = assessments.update(manager, "ASM-1", j(`{"status":"approved","nextReviewDate":"2099-12-31"}`));
    assert(a.approvedBy == "manager");
    assert(notified(c, technician, "notification.assessment.approved"));
    // the approved content is sealed: a technician cannot change the basis of the criticality afterwards
    assert(throws!ConflictException(() { assessments.update(technician, "ASM-1", j(`{"likelihood":1}`)); }));

    // the equipment takes criticality and risk score from its approved assessment
    auto e = c.useCase!Equipment.get(engineer, "EQ-1");
    assert(e.criticality == Criticality.high && e.riskScore == 16);
    assert(notified(c, engineer, "notification.equipment.critical"));

    // a newer approved assessment archives the previous one and replaces the criticality
    assessments.create(technician, j(`{"id":"ASM-2","name":"After redundancy","equipmentId":"EQ-1","likelihood":2,
        "productionImpact":2,"findings":"Standby pump installed","status":"completed"}`));
    assessments.update(manager, "ASM-2", j(`{"status":"approved","nextReviewDate":"2099-12-31"}`));
    assert(assessments.get(engineer, "ASM-1").status == AssessmentStatus.archived);
    e = c.useCase!Equipment.get(engineer, "EQ-1");
    assert(e.criticality == Criticality.low && e.riskScore == 4);
    // archived assessments are sealed; reopening an approved one is not possible
    assert(throws!ConflictException(() { assessments.update(manager, "ASM-1", j(`{"name":"x"}`)); }));
    assert(throws!ConflictException(() { assessments.update(manager, "ASM-2", j(`{"status":"inProgress"}`)); }));

    // risk matrix: one assessed piece of equipment in cell (2, 2)
    auto m = c.operations.riskMatrix(engineer);
    assert(m["total"].get!long == 1 && m["unassessed"].get!long == 0);
    foreach (cell; m["cells"].byValue)
        assert(cell["count"].get!long == (cell["likelihood"].get!long == 2 && cell["consequence"].get!long == 2 ? 1 : 0));

    // removing the approved assessment resets the equipment
    assessments.remove(engineer, "ASM-2");
    assert(c.useCase!Equipment.get(engineer, "EQ-1").criticality == Criticality.unassessed);
}

// Condition monitoring: readings, status from thresholds, breaches, notifications, roll-up; risk profile
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    plant(c, engineer, manager);
    auto indicators = c.useCase!Indicator;

    assert(throws!ValidationException(() { indicators.create(technician, j(`{"name":"T","unit":"°C","equipmentId":"EQ-1",
        "thresholdWarning":90,"thresholdCritical":80}`)); }));
    auto t = indicators.create(technician, j(`{"id":"IND-1","name":"Bearing temperature","unit":"°C","equipmentId":"EQ-1",
        "indicatorType":"temperature","thresholdWarning":70,"thresholdCritical":85}`));
    assert(t.status == IndicatorStatus.unknown);                                     // no reading yet
    t = indicators.update(technician, "IND-1", j(`{"currentValue":65}`));
    assert(t.status == IndicatorStatus.normal && t.measuredAt.length && t.breaches == 0);
    t = indicators.update(technician, "IND-1", j(`{"currentValue":78}`));
    assert(t.status == IndicatorStatus.warning && t.previousValue == 65 && t.breaches == 1);
    assert(notified(c, engineer, "notification.indicator.warning"));
    t = indicators.update(technician, "IND-1", j(`{"currentValue":91}`));
    assert(t.status == IndicatorStatus.critical && t.breaches == 2);
    assert(notified(c, engineer, "notification.indicator.critical"));
    assert(c.useCase!Equipment.get(engineer, "EQ-1").conditionStatus == IndicatorStatus.critical);
    // the status is never taken from clients
    t = indicators.update(technician, "IND-1", j(`{"status":"normal"}`));
    assert(t.status == IndicatorStatus.critical);

    // a falling indicator (oil pressure) is critical below its threshold
    auto p = indicators.create(technician, j(`{"name":"Oil pressure","unit":"bar","equipmentId":"EQ-1","direction":"below",
        "thresholdWarning":2.5,"thresholdCritical":1.5,"currentValue":3.2,"measuredAt":"2026-12-20T08:00:00Z"}`));
    assert(p.status == IndicatorStatus.normal);

    // risk profile
    c.useCase!FailureMode.create(technician, j(`{"name":"Bearing wear","equipmentId":"EQ-1","severity":6,"occurrence":5,"detection":4}`));
    c.useCase!FailureMode.create(technician, j(`{"name":"Coupling misalignment","equipmentId":"EQ-1","severity":5,"occurrence":3,"detection":3}`));
    auto r = c.operations.riskProfile(engineer, "EQ-1");
    assert(r["failureModes"].length == 2 && r["failureModes"][0]["riskPriorityNumber"].get!long == 120);
    assert(r["indicators"].length == 2 && r["conditionStatus"].get!string == "critical" && r["highestRpn"].get!long == 120);
    assert(throws!NotFoundException(() { c.operations.riskProfile(engineer, "EQ-404"); }));
    indicators.update(technician, "IND-1", j(`{"currentValue":60}`));
    assert(c.useCase!Equipment.get(engineer, "EQ-1").conditionStatus == IndicatorStatus.normal);
}

// Housekeeping, notifications, central search and the overview
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    plant(c, engineer, manager);

    // overdue mitigation, review and maintenance are flagged once and notified
    c.useCase!FailureMode.create(technician, j(`{"id":"FM-9","name":"Impeller erosion","equipmentId":"EQ-1","assignedTo":"technician",
        "dueDate":"2099-01-01","severity":4,"occurrence":4,"detection":4}`));
    c.useCase!Equipment.update(engineer, "EQ-1", j(`{"nextMaintenanceDate":"2099-01-01"}`));
    // move the dates into the past behind the use cases' back (as time passes)
    FailureMode f;
    c.repository!FailureMode.tryFind(defaultTenant, "FM-9", f);
    f.dueDate = "2026-01-01";
    c.repository!FailureMode.save(f);
    Equipment e;
    c.repository!Equipment.tryFind(defaultTenant, "EQ-1", e);
    e.nextMaintenanceDate = "2026-01-01";
    c.repository!Equipment.save(e);
    runHousekeeping(c);
    assert(c.useCase!FailureMode.get(viewer, "FM-9").overdue && c.useCase!Equipment.get(viewer, "EQ-1").maintenanceOverdue);
    assert(notified(c, technician, "notification.failure-modes.overdue"));
    assert(notified(c, engineer, "notification.equipment.overdue"));
    auto before = c.notifications.inbox(technician, null)["items"].length;
    runHousekeeping(c);
    assert(c.notifications.inbox(technician, null)["items"].length == before);     // notified once

    // central search over all entity sets
    auto hits = c.search.search(viewer, "feed", 5);
    assert(hits["total"].get!long >= 1);
    assert(c.search.search(viewer, "P-101", 5)["total"].get!long >= 1);

    // overview: tiles, metrics, attention, risk matrix
    auto o = c.overview.overview(viewer);
    assert(o["tiles"].length == 8 && o["metrics"]["equipment"].get!long == 1 && o["metrics"]["maintenanceOverdue"].get!long == 1);
    assert(o["alerts"]["overdueMaintenance"].get!long == 1 && o["alerts"]["overdueMitigations"].get!long == 1);
    assert(o["riskMatrix"]["unassessed"].get!long == 1 && o["metrics"]["availability"].get!double == 100);
    auto attention = c.overview.attention(viewer);
    assert(attention["total"].get!long >= 2);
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
    assert(throws!AspException(() { c.authentication.login("", "viewer", demoPassword); }));

    // password change checks the current password and the policy
    auto engineer = login(c, "engineer");
    assert(throws!ValidationException(() { c.authentication.changePassword(engineer, "wrong", "NewPassword123"); }));
    assert(throws!ValidationException(() { c.authentication.changePassword(engineer, demoPassword, "short"); }));
    c.authentication.changePassword(engineer, demoPassword, "NewPassword123");
    assert(login(c, "engineer", "NewPassword123").username == "engineer");

    // profile
    User u;
    assert(c.authentication.updateProfile(engineer, "Erin E.", "erin@example.com", "de", u));
    assert(u.displayName == "Erin E." && u.language == "de");
    assert(throws!ValidationException(() { User x; c.authentication.updateProfile(engineer, "Erin", "not-an-email", "en", x); }));
}

// User and role management: custom roles, grantable scopes, last administrator, roles in use
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto engineer = login(c, "engineer");

    assert(throws!AccessDeniedException(() { c.iam.list(engineer); }));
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
    assert(throws!AspException(() { roles.remove(admin, "Viewer"); }));

    // the last administrator cannot lock themselves out
    assert(throws!AspException(() { c.iam.update(admin, admin.userId, j(`{"active":false}`)); }));
    // audit log records the changes
    assert(c.iam.auditTrail(admin, 100).length > 0);
}

// Multi-tenancy: isolation, onboarding with a first administrator, user limit, suspension, offboarding
unittest {
    auto c = testContainer();
    auto operator = login(c, "admin", "Bootstrap12345");
    auto engineer = login(c, "engineer");

    // only platform operators of the provider tenant manage tenants
    assert(throws!AccessDeniedException(() { c.tenants.list(engineer); }));
    auto created = c.tenants.create(operator, j(`{"id":"globex","name":"Globex Machines","maxUsers":2,
        "adminUsername":"admin","adminPassword":"Globex-Secure-26"}`));
    assert(created["id"].get!string == "globex");
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"Globex!","name":"x","adminPassword":"Globex-Secure-26"}`)); }));
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"globex","name":"x","adminPassword":"Globex-Secure-26"}`)); }));

    // the tenant administrator works in its own tenant only
    auto globex = login(c, "admin", "Globex-Secure-26", "globex");
    assert(globex.tenantId == "globex" && globex.has(Scope.Admin) && !globex.has(Scope.TenantAdmin));
    assert(throws!AccessDeniedException(() { c.tenants.list(globex); }));
    auto locations = c.useCase!Location;
    locations.create(globex, j(`{"id":"FL-1","name":"Globex works"}`));
    locations.create(engineer, j(`{"id":"FL-1","name":"Provider works"}`));   // same key, other tenant
    assert(locations.list(globex, ListQuery.init).total == 1);
    assert(locations.list(engineer, ListQuery.init).total == 1);
    assert(locations.list(engineer, ListQuery.init).items[0].name == "Provider works");
    assert(locations.get(globex, "FL-1").name == "Globex works");
    auto own = locations.create(engineer, j(`{"name":"Provider pump house"}`));
    assert(throws!NotFoundException(() { locations.get(globex, own.id); }));
    // references are resolved within the tenant only
    assert(throws!ValidationException(() { c.useCase!Equipment.create(globex, j(`{"name":"X","locationId":"` ~ own.id ~ `"}`)); }));
    locations.remove(engineer, own.id);
    assert(c.search.search(globex, "Provider works")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"engineer","roles":["ReliabilityEngineer"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(locations.list(engineer, ListQuery.init).total == 1);
}

// File storage: authorizations per scope, validation, attachments, integrity, audit, tenant isolation
unittest {
    auto c = testContainer();
    auto technician = login(c, "technician");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    auto files = c.files;

    FileUpload up(string name, string content, string set = "", string id = "") {
        return FileUpload(name, "text/plain", cast(const(ubyte)[]) content, "", set, id);
    }

    // viewers only read; technicians and engineers upload
    assert(throws!AccessDeniedException(() { files.upload(viewer, up("x.txt", "x")); }));
    auto f = files.upload(engineer, up("C:\\docs\\pid-boiler.txt", "P&ID boiler"));
    assert(f.name == "pid-boiler.txt" && f.size == 11 && f.createdBy == "engineer" && f.sha256.length == 64);
    StoredFile meta;
    assert(cast(string) files.download(viewer, f.id, meta) == "P&ID boiler" && meta.id == f.id);
    assert(files.list(viewer, "", "", "BOILER").length == 1 && files.list(viewer, "", "", "nothing").length == 0);

    // empty, nameless, attached to a missing object or to something that is not a business object
    assert(throws!ValidationException(() { files.upload(engineer, up("e.txt", "")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("..", "x")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("a.txt", "x", "equipment", "missing")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("a.txt", "x", "users", "U1")); }));

    // the technician attaches an inspection photo to a piece of equipment
    c.useCase!Location.create(engineer, j(`{"id":"FL-1","name":"Plant"}`));
    auto d = c.useCase!Equipment.create(engineer, j(`{"name":"Feed pump","locationId":"FL-1"}`));
    auto cert = files.upload(technician, up("photo.txt", "leak", "equipment", d.id));
    assert(files.list(viewer, "equipment", d.id).length == 1 && files.list(viewer, "equipment", "other").length == 0);

    // own files may be changed and deleted, files of others only with Approve
    assert(files.describe(technician, cert.id, "Seal leakage").description == "Seal leakage");
    assert(throws!AccessDeniedException(() { files.remove(engineer, cert.id); }));
    assert(throws!AccessDeniedException(() { files.remove(viewer, cert.id); }));
    assert(ManageFilesUseCase.mayChange(manager, cert) && !ManageFilesUseCase.mayChange(engineer, cert));
    files.remove(manager, cert.id);
    assert(throws!NotFoundException(() { files.get(viewer, cert.id); }));

    auto admin = login(c, "admin", "Bootstrap12345");
    auto trail = c.iam.auditTrail(admin, 100);
    foreach (action; ["file.upload", "file.download", "file.delete"])
        assert(trail.canFind!(e => e.action == action), action);

    // other tenants see nothing
    auto acme = login(c, "engineer", demoPassword, "acme");
    assert(files.list(acme).length == 0);
    assert(throws!NotFoundException(() { files.get(acme, f.id); }));
    assert(files.usage(viewer).files == 1 && files.usage(viewer).bytes == 11);
}

// File storage limits: largest file and tenant quota
unittest {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.demoPassword = demoPassword;
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    config.seedDemoData = false;
    config.files.maxFileMb = 1;
    config.files.tenantQuotaMb = 2;
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    auto technician = login(c, "technician");
    auto mb = new ubyte[1 << 20];
    assert(throws!ValidationException(() { c.files.upload(technician, FileUpload("big.bin", "", new ubyte[(1 << 20) + 1])); }));
    c.files.upload(technician, FileUpload("a.bin", "", mb));
    c.files.upload(technician, FileUpload("b.bin", "", mb));
    assert(throws!ConflictException(() { c.files.upload(technician, FileUpload("c.bin", "", [1])); }));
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
    assert(c.useCase!Equipment.list(viewer, ListQuery.init).total > 0);
    auto o = c.overview.overview(viewer);
    assert(o["metrics"]["openFailureModes"].get!long > 0 && o["metrics"]["criticalEquipment"].get!long > 0);
    assert(o["riskMatrix"]["total"].get!long > o["riskMatrix"]["unassessed"].get!long);
    auto acme = login(c, "engineer", demoPassword, "acme");
    assert(c.useCase!Equipment.list(acme, ListQuery.init).total > 0);
}

// The web UI is translated: shell, entities, values, administration, files and help
unittest {
    auto m = new MessageCatalogs;
    foreach (key; ["ui.signIn", "group.assetRegister", "entity.locations", "value.inMaintenance", "admin.matrix", "files.upload",
            "help.fmea.p1", "scope.Collaborate", "alert.overdueMaintenance", "insight.failureModes", "dashboard.riskMatrix"])
        assert(m.text("en", key) != key && m.text("de", key) != key && m.text("en", key) != m.text("de", key), key);
}
