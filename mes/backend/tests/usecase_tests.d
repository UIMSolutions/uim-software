/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, unique keys, lifecycle rules, order release and default operation, operation start,
/// confirmations with roll-up and tolerance, consumptions from batches, completion gate and output batch,
/// rejected inspections with nonconformances, downtimes, batch genealogy, OEE, authentication lockout and IAM.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import neko.services.mes;

private Container testContainer(double underdeliveryTolerance = 0) {
    AppConfig config;
    config.operations.underdeliveryTolerance = underdeliveryTolerance;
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

/// Master data of a small plant: an assembly work center, a test bench, the product and two components with
/// released batches.
private struct Plant {
    WorkCenter assembly, test;
    Material pump, housing, seal;
    Batch housings, seals;
}

private Plant buildPlant(Container c, const ref Principal operator, const ref Principal supervisor) {
    Plant p;
    p.assembly = c.useCase!WorkCenter.create(operator, j(`{"workCenterCode":"ASM-01","name":"Assembly","idealRatePerHour":10}`));
    p.test = c.useCase!WorkCenter.create(operator, j(`{"workCenterCode":"TST-01","name":"Test bench","category":"testing"}`));
    p.pump = c.useCase!Material.create(operator, j(`{"materialNumber":"FG-1","name":"Pump","baseUnit":"PC","scrapAllowancePercent":5,"shelfLifeDays":10}`));
    p.housing = c.useCase!Material.create(operator, j(`{"materialNumber":"SF-1","name":"Housing","materialType":"semiFinished"}`));
    p.seal = c.useCase!Material.create(operator, j(`{"materialNumber":"RM-1","name":"Seal","materialType":"raw"}`));
    p.housings = c.useCase!Batch.create(operator, Json(["batchNumber": Json("H-1"), "materialId": Json(p.housing.id),
        "quantity": Json(100)]));
    p.housings = c.useCase!Batch.update(supervisor, p.housings.id, j(`{"status":"released"}`));
    p.seals = c.useCase!Batch.create(operator, Json(["batchNumber": Json("S-1"), "materialId": Json(p.seal.id),
        "quantity": Json(30)]));
    p.seals = c.useCase!Batch.update(supervisor, p.seals.id, j(`{"status":"released"}`));
    return p;
}

private ProductionOrder order(Container c, const ref Principal p, const ref Plant plant, double quantity) {
    return c.useCase!ProductionOrder.create(p, Json(["orderNumber": Json("PO-" ~ c.ids.next("x")),
        "materialId": Json(plant.pump.id), "workCenterId": Json(plant.assembly.id), "plannedQuantity": Json(quantity),
        "plannedStart": Json("2026-12-01"), "plannedEnd": Json("2026-12-05")]));
}

private Operation[] operationsOf(Container c, string orderId) {
    Operation[] result;
    foreach (o; c.repository!Operation.findAll(defaultTenant))
        if (o.productionOrderId == orderId) result ~= o;
    return result;
}

// CRUD, authorization, validation, references, unique keys, tenant isolation, lifecycle
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto operator = login(c, "operator", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");

    auto centers = c.useCase!WorkCenter;
    auto wc = centers.create(operator, j(`{"workCenterCode":"ASM-01","name":"Assembly"}`));
    assert(wc.id[0 .. 3] == "WC-" && wc.tenantId == defaultTenant && wc.createdBy == "operator");
    assert(wc.status == WorkCenterStatus.active && wc.hoursPerShift == 8);

    // viewers read but do not write
    assert(centers.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { centers.create(viewer, j(`{"workCenterCode":"X","name":"X"}`)); }));

    // field validation collects all errors
    try {
        c.useCase!ProductionOrder.create(operator, j(`{"plannedQuantity":0,"plannedStart":"2026-12-05","plannedEnd":"2026-12-01"}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 4); // orderNumber, materialId, plannedQuantity, plannedEnd
    }
    assert(throws!ValidationException(() { centers.create(operator, j(`{"workCenterCode":"Y","name":"Y","hoursPerShift":30}`)); }));

    // unique business keys
    assert(throws!ConflictException(() { centers.create(operator, j(`{"workCenterCode":"ASM-01","name":"Twin"}`)); }));
    auto mat = c.useCase!Material.create(operator, j(`{"materialNumber":"FG-1","name":"Pump","baseUnit":"PC"}`));
    auto mat2 = c.useCase!Material.create(operator, j(`{"materialNumber":"FG-2","name":"Valve"}`));
    auto batches = c.useCase!Batch;
    batches.create(operator, Json(["batchNumber": Json("B1"), "materialId": Json(mat.id)]));
    assert(throws!ConflictException(() { batches.create(operator, Json(["batchNumber": Json("B1"), "materialId": Json(mat.id)])); }));
    batches.create(operator, Json(["batchNumber": Json("B1"), "materialId": Json(mat2.id)]));   // same number, other material

    // references must exist; unit of measure defaults from the material master
    assert(throws!ValidationException(() {
        c.useCase!ProductionOrder.create(operator, j(`{"orderNumber":"1","materialId":"MAT-NOPE","plannedQuantity":5}`));
    }));
    auto po = c.useCase!ProductionOrder.create(operator, Json(["orderNumber": Json("1"), "materialId": Json(mat.id),
        "plannedQuantity": Json(5)]));
    assert(po.unit == "PC" && po.status == OrderStatus.created);

    // operation numbers are unique per order and have 4 digits
    c.useCase!Operation.create(operator, Json(["productionOrderId": Json(po.id), "operationNumber": Json("0010"),
        "name": Json("Assemble"), "workCenterId": Json(wc.id)]));
    assert(throws!ConflictException(() {
        c.useCase!Operation.create(operator, Json(["productionOrderId": Json(po.id), "operationNumber": Json("0010"),
            "name": Json("Twin"), "workCenterId": Json(wc.id)]));
    }));
    assert(throws!ValidationException(() {
        c.useCase!Operation.create(operator, Json(["productionOrderId": Json(po.id), "operationNumber": Json("20"),
            "name": Json("Test"), "workCenterId": Json(wc.id)]));
    }));

    // system quantities cannot be typed in
    auto changed = c.useCase!ProductionOrder.update(operator, po.id, j(`{"confirmedQuantity":99,"notes":"x"}`));
    assert(changed.confirmedQuantity == 0 && changed.notes == "x");

    // filters, search, paging
    ListQuery q;
    q.filters["materialId"] = mat2.id;
    assert(batches.list(operator, q).total == 1);
    q = ListQuery.init;
    q.search = "valve";
    assert(c.useCase!Material.list(operator, q).total == 1);
    q = ListQuery.init;
    q.top = 1;
    assert(batches.list(operator, q).items.length == 1 && batches.list(operator, q).total == 2);

    // tenant isolation
    Principal foreign = admin;
    foreign.tenantId = "other-tenant";
    assert(centers.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { centers.get(foreign, wc.id); }));

    // lifecycle: release needs Approve; transitions follow the state machine; on hold needs a reason
    auto orders = c.useCase!ProductionOrder;
    assert(throws!AccessDeniedException(() { orders.update(operator, po.id, j(`{"status":"released"}`)); }));
    assert(throws!ConflictException(() { orders.update(operator, po.id, j(`{"status":"completed"}`)); }));
    assert(throws!AccessDeniedException(() {
        orders.create(operator, Json(["orderNumber": Json("2"), "materialId": Json(mat.id), "plannedQuantity": Json(5),
            "status": Json("released")]));
    }));
    assert(orders.update(admin, po.id, j(`{"status":"released"}`)).releasedBy == "admin");
    assert(throws!ValidationException(() { orders.update(operator, po.id, j(`{"status":"onHold"}`)); }));
    orders.update(operator, po.id, j(`{"status":"onHold","holdReason":"Missing seals"}`));
    orders.update(operator, po.id, j(`{"status":"cancelled"}`));
    assert(throws!ConflictException(() { orders.update(admin, po.id, j(`{"notes":"too late"}`)); }));   // sealed

    // blocked materials cannot be released
    auto blockedMat = c.useCase!Material.create(operator, j(`{"materialNumber":"FG-3","name":"Old","status":"blocked"}`));
    auto po3 = orders.create(operator, Json(["orderNumber": Json("3"), "materialId": Json(blockedMat.id), "plannedQuantity": Json(5)]));
    assert(throws!ConflictException(() { orders.update(admin, po3.id, j(`{"status":"released"}`)); }));

    // overview tiles follow the launchpad order
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "work-centers");
    assert(overview["tiles"].length == 10);
}

// Execution: release → default operation → start → confirmations (tolerance, roll-up) → consumptions →
// completion gate (5 % under-delivery tolerance) → output batch
unittest {
    auto c = testContainer(5);
    auto operator = login(c, "operator", "DemoUser12345");
    auto supervisor = login(c, "supervisor", "DemoUser12345");
    auto plant = buildPlant(c, operator, supervisor);
    auto orders = c.useCase!ProductionOrder;
    auto ops = c.useCase!Operation;
    auto confirmations = c.useCase!ProductionConfirmation;
    auto consumptions = c.useCase!MaterialConsumption;

    auto po = order(c, operator, plant, 50);
    assert(po.unit == "PC");
    // operations cannot start before the release
    auto early = ops.create(operator, Json(["productionOrderId": Json(po.id), "operationNumber": Json("0020"),
        "name": Json("Test"), "workCenterId": Json(plant.test.id)]));
    assert(early.plannedQuantity == 50 && early.unit == "PC");
    assert(throws!ConflictException(() { ops.update(operator, early.id, j(`{"status":"active"}`)); }));
    ops.remove(operator, early.id);

    // release creates the default operation 0010 at the lead work center
    po = orders.update(supervisor, po.id, j(`{"status":"released"}`));
    auto list = operationsOf(c, po.id);
    assert(list.length == 1 && list[0].operationNumber == "0010" && list[0].workCenterId == plant.assembly.id);
    auto op = list[0];
    assert(op.name == "Produce Pump" && op.plannedQuantity == 50);

    // confirmations need an active operation; starting the operation puts the order in process
    assert(throws!ConflictException(() {
        confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(10)]));
    }));
    op = ops.update(operator, op.id, j(`{"status":"active"}`));
    assert(op.startedBy == "operator" && op.startedAt.length);
    po = orders.get(operator, po.id);
    assert(po.status == OrderStatus.inProcess && po.actualStart.length);

    // a work center in maintenance accepts no confirmations
    c.useCase!WorkCenter.update(operator, plant.assembly.id, j(`{"status":"maintenance"}`));
    assert(throws!ConflictException(() {
        confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(10)]));
    }));
    c.useCase!WorkCenter.update(operator, plant.assembly.id, j(`{"status":"active"}`));

    // empty confirmations, scrap without reason and over-confirmation are rejected
    assert(throws!ValidationException(() { confirmations.create(operator, Json(["operationId": Json(op.id)])); }));
    assert(throws!ValidationException(() {
        confirmations.create(operator, Json(["operationId": Json(op.id), "scrapQuantity": Json(1)]));
    }));
    assert(throws!ValidationException(() {
        confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(56)]));   // > 50 + 10 %
    }));

    auto c1 = confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(30),
        "scrapQuantity": Json(2), "scrapReason": Json("Leak")]));
    assert(c1.productionOrderId == po.id && c1.workCenterId == plant.assembly.id && c1.unit == "PC");
    assert(c1.postedBy == "operator");
    op = ops.get(operator, op.id);
    assert(op.confirmedQuantity == 30 && op.scrapQuantity == 2);
    po = orders.get(operator, po.id);
    assert(po.confirmedQuantity == 30 && po.scrapQuantity == 2);

    // postings cannot be changed, only reversed with a reason (Approve)
    assert(throws!ConflictException(() { confirmations.update(supervisor, c1.id, j(`{"yieldQuantity":31}`)); }));
    assert(throws!AccessDeniedException(() {
        confirmations.update(operator, c1.id, j(`{"status":"reversed","reversalReason":"typo"}`));
    }));
    assert(throws!ValidationException(() { confirmations.update(supervisor, c1.id, j(`{"status":"reversed"}`)); }));
    confirmations.update(supervisor, c1.id, j(`{"status":"reversed","reversalReason":"Wrong order"}`));
    assert(ops.get(operator, op.id).confirmedQuantity == 0 && orders.get(operator, po.id).scrapQuantity == 0);

    // consumptions: released batch, enough quantity; reduce the batch, empty batches are consumed
    auto hold = c.useCase!Batch.create(operator, Json(["batchNumber": Json("H-2"), "materialId": Json(plant.housing.id),
        "quantity": Json(10)]));
    assert(throws!ConflictException(() {
        consumptions.create(operator, Json(["productionOrderId": Json(po.id), "batchId": Json(hold.id), "quantity": Json(1)]));
    }));
    assert(throws!ConflictException(() {
        consumptions.create(operator, Json(["productionOrderId": Json(po.id), "batchId": Json(plant.seals.id), "quantity": Json(31)]));
    }));
    auto k1 = consumptions.create(operator, Json(["productionOrderId": Json(po.id), "batchId": Json(plant.housings.id),
        "quantity": Json(48)]));
    assert(k1.materialId == plant.housing.id);
    assert(c.useCase!Batch.get(operator, plant.housings.id).quantity == 52);
    auto k2 = consumptions.create(operator, Json(["productionOrderId": Json(po.id), "batchId": Json(plant.seals.id),
        "quantity": Json(30)]));
    assert(c.useCase!Batch.get(operator, plant.seals.id).status == BatchStatus.consumed);
    consumptions.update(supervisor, k2.id, j(`{"status":"reversed","reversalReason":"Returned"}`));
    auto seals = c.useCase!Batch.get(operator, plant.seals.id);
    assert(seals.status == BatchStatus.released && seals.quantity == 30);

    // final confirmation completes the operation; an in-process inspection blocks the completion
    confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(49), "scrapQuantity": Json(1),
        "scrapReason": Json("Leak"), "finalConfirmation": Json(true)]));
    op = ops.get(operator, op.id);
    assert(op.status == OperationStatus.completed && op.completedBy == "operator");
    auto qi = c.useCase!QualityInspection.create(operator, Json(["characteristic": Json("Pressure"),
        "productionOrderId": Json(po.id), "inspectionType": Json("finalInspection"), "lowerLimit": Json(9),
        "upperLimit": Json(11), "measuredValue": Json(12), "status": Json("recorded")]));
    assert(qi.materialId == plant.pump.id && !qi.withinTolerance && qi.inspectedBy == "operator");

    auto r = c.operations.readiness(operator, po.id);
    assert(!r.ready && r.blockers == ["gate.openInspections"] && r.confirmed == 49);
    assert(r.warnings == ["gate.partialDelivery", "gate.noFinalInspection"]);
    try {
        orders.update(operator, po.id, j(`{"status":"completed"}`));
        assert(false);
    } catch (MesException e) {
        assert(e.messageKey == "error.completionGate" && e.fieldErrors[0].messageKey == "gate.openInspections");
    }

    // out-of-tolerance results are accepted only with a deviation reason
    assert(throws!ValidationException(() {
        c.useCase!QualityInspection.update(supervisor, qi.id, j(`{"status":"accepted"}`));
    }));
    c.useCase!QualityInspection.update(supervisor, qi.id, j(`{"status":"accepted","deviationReason":"Within customer spec"}`));

    // 49 of 50 is within the under-delivery tolerance: a warning only
    r = c.operations.readiness(operator, po.id);
    assert(r.ready && r.warnings == ["gate.partialDelivery"]);
    assert(throws!ConflictException(() {   // the operation is completed
        confirmations.create(operator, Json(["operationId": Json(op.id), "yieldQuantity": Json(1)]));
    }));

    po = orders.update(operator, po.id, j(`{"status":"completed"}`));
    assert(po.actualEnd.length);
    po = orders.get(operator, po.id);
    auto output = c.useCase!Batch.get(operator, po.outputBatchId);
    assert(output.status == BatchStatus.qualityHold && output.quantity == 49 && output.unit == "PC");
    assert(output.productionOrderId == po.id && output.expiryDate.length == 10);

    // genealogy: the pump batch was made from the housing batch
    auto g = c.operations.genealogy(operator, output.id);
    assert(g["whereFrom"].length == 1 && g["whereFrom"][0]["batchId"].get!string == plant.housings.id);
    auto used = c.operations.genealogy(operator, plant.housings.id);
    assert(used["whereUsed"].length == 1 && used["whereUsed"][0]["batchId"].get!string == output.id);

    // closing needs Approve; closed orders are sealed
    assert(throws!AccessDeniedException(() { orders.update(operator, po.id, j(`{"status":"closed"}`)); }));
    orders.update(supervisor, po.id, j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { orders.update(supervisor, po.id, j(`{"notes":"late"}`)); }));
    assert(throws!ConflictException(() {
        confirmations.update(supervisor, c1.id, j(`{"reversalReason":"other"}`));
    }));
}

// Quality: rejected inspection blocks the batch and opens a major nonconformance; disposition and closing rules
unittest {
    auto c = testContainer();
    auto operator = login(c, "operator", "DemoUser12345");
    auto supervisor = login(c, "supervisor", "DemoUser12345");
    auto plant = buildPlant(c, operator, supervisor);
    auto inspections = c.useCase!QualityInspection;

    auto qi = inspections.create(operator, Json(["characteristic": Json("Seal surface"), "batchId": Json(plant.seals.id),
        "inspectionType": Json("incoming"), "sampleSize": Json(13), "defectCount": Json(3)]));
    assert(qi.materialId == plant.seal.id && !qi.withinTolerance);
    assert(throws!ConflictException(() { inspections.update(operator, qi.id, j(`{"status":"accepted"}`)); }));   // planned → accepted
    qi = inspections.update(operator, qi.id, j(`{"status":"recorded"}`));
    assert(throws!AccessDeniedException(() { inspections.update(operator, qi.id, j(`{"status":"rejected"}`)); }));
    qi = inspections.update(supervisor, qi.id, j(`{"status":"rejected"}`));
    assert(qi.decisionBy == "supervisor");

    auto batch = c.useCase!Batch.get(operator, plant.seals.id);
    assert(batch.status == BatchStatus.blocked && batch.blockReason.length);
    Nonconformance[] ncs = c.useCase!Nonconformance.list(operator, ListQuery.init).items;
    assert(ncs.length == 1 && ncs[0].severity == Severity.major && ncs[0].inspectionId == qi.id);
    assert(ncs[0].materialId == plant.seal.id && ncs[0].quantity == 13);

    // a second rejection does not duplicate it
    c.operations.postRejection(qi);
    assert(c.useCase!Nonconformance.list(operator, ListQuery.init).total == 1);

    auto ncUc = c.useCase!Nonconformance;
    auto nc = ncs[0];
    assert(throws!ValidationException(() { ncUc.update(supervisor, nc.id, j(`{"status":"dispositioned"}`)); }));
    assert(throws!AccessDeniedException(() {
        ncUc.update(operator, nc.id, j(`{"status":"dispositioned","disposition":"returnToVendor"}`));
    }));
    nc = ncUc.update(supervisor, nc.id, j(`{"status":"dispositioned","disposition":"returnToVendor"}`));
    assert(nc.dispositionBy == "supervisor");
    assert(throws!ValidationException(() { ncUc.update(supervisor, nc.id, j(`{"status":"closed"}`)); }));
    nc = ncUc.update(supervisor, nc.id, j(`{"status":"closed","rootCause":"Supplier polishing step skipped"}`));
    assert(nc.closedBy == "supervisor");
    assert(throws!ConflictException(() { ncUc.update(supervisor, nc.id, j(`{"title":"changed"}`)); }));

    // a variable characteristic within limits and without defects is within tolerance
    auto ok = inspections.create(operator, Json(["characteristic": Json("Diameter"), "batchId": Json(plant.housings.id),
        "lowerLimit": Json(49.9), "upperLimit": Json(50.1), "measuredValue": Json(50)]));
    assert(ok.withinTolerance);
    assert(throws!ValidationException(() {
        inspections.create(operator, Json(["characteristic": Json("Bad"), "lowerLimit": Json(2), "upperLimit": Json(1)]));
    }));
}

// Downtimes and OEE
unittest {
    auto c = testContainer();
    auto operator = login(c, "operator", "DemoUser12345");
    auto supervisor = login(c, "supervisor", "DemoUser12345");
    auto plant = buildPlant(c, operator, supervisor);
    auto downtimes = c.useCase!DowntimeEvent;

    auto open = downtimes.create(operator, Json(["workCenterId": Json(plant.test.id), "reason": Json("setup")]));
    assert(open.startedAt.length && open.durationMinutes == 0 && open.status == DowntimeStatus.open);
    auto d = downtimes.create(operator, Json(["workCenterId": Json(plant.assembly.id),
        "startedAt": Json("2026-12-02T08:00"), "endedAt": Json("2026-12-02T09:30:00Z"), "reason": Json("breakdown")]));
    assert(d.durationMinutes == 90);
    assert(throws!ValidationException(() {
        downtimes.create(operator, Json(["workCenterId": Json(plant.assembly.id), "startedAt": Json("2026-12-02T08:00"),
            "endedAt": Json("2026-12-02T07:00")]));
    }));
    assert(throws!ValidationException(() {
        downtimes.create(operator, Json(["workCenterId": Json(plant.assembly.id), "startedAt": Json("yesterday")]));
    }));
    auto closed = downtimes.update(operator, open.id, j(`{"status":"closed"}`));
    assert(closed.endedAt.length);

    // 2026-12-02: assembly planned 8 h, 90 min down → availability 81.25 %
    auto perf = c.operations.performance(defaultTenant, "2026-12-02");
    foreach (wc; perf["workCenters"].byValue)
        if (wc["workCenterId"].get!string == plant.assembly.id) {
            assert(wc["downtimeMinutes"].get!double == 90);
            assert(wc["availability"].get!double > 81.2 && wc["availability"].get!double < 81.3);
        }
    auto o = c.overview.overview(operator);
    assert(o["performance"]["workCenters"].length == 2);
    assert(o["alerts"]["openDowntimes"].get!long == 1);   // the breakdown was recorded with an end but not closed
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
        c.iam.create(admin, j(`{"username":"operator","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Planner"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, j(`{"username":"ops","password":"Operator12345","roles":["ProductionOperator","ProductionSupervisor"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    assert(opsPrincipal.has(Scope.Approve) && !opsPrincipal.has(Scope.Admin));
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["ProductionOperator", "ProductionSupervisor"]);
}

// Demo seed data loads and is consistent (all references resolve, all rules pass)
unittest {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    seedDemoData(c, "data/seed/demo.json");
    auto admin = login(c, "admin", "Bootstrap12345");
    assert(c.useCase!WorkCenter.list(admin, ListQuery.init).total == 5);
    assert(c.useCase!ProductionOrder.list(admin, ListQuery.init).total == 5);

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

    auto o = c.overview.overview(admin);
    assert(o["alerts"]["overdueOrders"].get!long >= 1);
    assert(o["alerts"]["ordersOnHold"].get!long == 1);
    assert(o["alerts"]["activeOperations"].get!long == 1);
    assert(o["alerts"]["inspectionsToDecide"].get!long == 1);
    assert(o["alerts"]["openNonconformances"].get!long == 2);
    assert(o["alerts"]["batchesOnHold"].get!long == 1);
    assert(o["alerts"]["openDowntimes"].get!long == 1);
    assert(o["alerts"]["workCentersUnavailable"].get!long == 1);
    assert(o["orders"].length == 3);
    assert(o["performance"]["workCenters"].length == 5);

    assert(c.operations.readiness(admin, "PO-1001").ready);
    auto blocked = c.operations.readiness(admin, "PO-1002");
    assert(!blocked.ready && blocked.blockers == ["gate.openOperations", "gate.notConfirmed", "gate.openInspections"]);
    assert(blocked.warnings.canFind("gate.minorNonconformances"));

    // genealogy across two levels: cast blank → housing batch → (consumed by PO-1002)
    auto g = c.operations.genealogy(admin, "BAT-H100");
    assert(g["whereFrom"].length == 1 && g["whereFrom"][0]["batchId"].get!string == "BAT-CAST1");
    assert(c.operations.genealogy(admin, "BAT-CAST1")["whereUsed"][0]["batchId"].get!string == "BAT-H100");
}
