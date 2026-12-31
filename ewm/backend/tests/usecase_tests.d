/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, unique keys, lifecycle rules, warehouse lock, goods receipt with putaway strategy,
/// FIFO picking, stock postings, goods issue gate, physical inventory, authentication lockout, sessions, rate limit, profile and IAM guards.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.ewm;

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

/// Quantity of a product in a bin (all quants).
private double stockIn(Container c, string binId, string productId) {
    double sum = 0;
    foreach (s; c.repository!StockItem.findAll(defaultTenant))
        if (s.storageBinId == binId && s.productId == productId) sum += s.quantity;
    return sum;
}

/// A small warehouse: door, staging, two rack bins (cap 100) and one bulk bin; one product.
private struct Layout {
    Warehouse wh;
    StorageBin door, staging, rack1, rack2, bulk;
    Product product;
}

private Layout buildLayout(Container c, const ref Principal p) {
    Layout l;
    l.wh = c.useCase!Warehouse.create(p, j(`{"warehouseNumber":"1710","name":"Hamburg","status":"active"}`));
    StorageBin bin(string code, string category, string type, double max) {
        auto payload = Json(["binCode": Json(code), "warehouseId": Json(l.wh.id), "category": Json(category),
            "storageType": Json(type), "maxQuantity": Json(max)]);
        return c.useCase!StorageBin.create(p, payload);
    }
    l.door = bin("GR-01", "door", "9010", 0);
    l.staging = bin("GI-01", "staging", "9020", 0);
    l.rack1 = bin("0010-01", "rack", "0010", 100);
    l.rack2 = bin("0010-02", "rack", "0010", 100);
    l.bulk = bin("0020-01", "bulk", "0020", 0);
    l.product = c.useCase!Product.create(p, j(`{"productNumber":"FG-1","name":"Espresso","baseUnit":"BAG",
        "putawayStorageType":"0010"}`));
    return l;
}

// CRUD, authorization, validation, references, unique keys, tenant isolation, lifecycle, warehouse lock
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");

    auto warehouses = c.useCase!Warehouse;
    auto wh = warehouses.create(clerk, j(`{"warehouseNumber":"1710","name":"Hamburg"}`));
    assert(wh.id[0 .. 3] == "WH-" && wh.tenantId == defaultTenant && wh.createdBy == "clerk");
    assert(wh.status == WarehouseStatus.planned && wh.timeZone == "UTC");

    // viewers read but do not write
    assert(warehouses.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { warehouses.create(viewer, j(`{"warehouseNumber":"1720","name":"X"}`)); }));

    // field validation collects all errors
    try {
        c.useCase!WarehouseTask.create(clerk, j(`{"processType":"internalMove","quantity":0}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 5); // warehouseId, productId, quantity, sourceBinId, destinationBinId
    }
    assert(throws!ValidationException(() { warehouses.create(clerk, j(`{"warehouseNumber":"17","name":"X"}`)); }));

    // unique business keys
    assert(throws!ConflictException(() { warehouses.create(clerk, j(`{"warehouseNumber":"1710","name":"Twin"}`)); }));
    auto bins = c.useCase!StorageBin;
    auto bin = bins.create(clerk, Json(["binCode": Json("0010-01"), "warehouseId": Json(wh.id)]));
    assert(throws!ConflictException(() { bins.create(clerk, Json(["binCode": Json("0010-01"), "warehouseId": Json(wh.id)])); }));
    auto other = warehouses.create(clerk, j(`{"warehouseNumber":"1720","name":"Munich","status":"active"}`));
    bins.create(clerk, Json(["binCode": Json("0010-01"), "warehouseId": Json(other.id)]));   // same code, other warehouse

    // references must exist; bins must belong to the object's warehouse
    assert(throws!ValidationException(() { bins.create(clerk, j(`{"binCode":"X","warehouseId":"WH-NOPE"}`)); }));
    auto product = c.useCase!Product.create(clerk, j(`{"productNumber":"FG-1","name":"Mug","baseUnit":"PC"}`));
    assert(throws!ValidationException(() {
        c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(other.id), "storageBinId": Json(bin.id),
            "productId": Json(product.id), "quantity": Json(5)]));
    }));
    // unit of measure defaults from the product master
    auto quant = c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(wh.id), "storageBinId": Json(bin.id),
        "productId": Json(product.id), "quantity": Json(5)]));
    assert(quant.unit == "PC");

    // batch-managed products need a batch
    auto coffee = c.useCase!Product.create(clerk, j(`{"productNumber":"FG-2","name":"Coffee","batchManaged":true}`));
    assert(throws!ValidationException(() {
        c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(wh.id), "storageBinId": Json(bin.id),
            "productId": Json(coffee.id), "quantity": Json(5)]));
    }));

    // filters, search, paging
    ListQuery q;
    q.filters["warehouseId"] = other.id;
    assert(bins.list(clerk, q).total == 1);
    q = ListQuery.init;
    q.search = "munich";
    assert(warehouses.list(clerk, q).total == 1);
    q = ListQuery.init;
    q.top = 1;
    assert(bins.list(clerk, q).items.length == 1 && bins.list(clerk, q).total == 2);

    // tenant isolation
    Principal foreign = admin;
    foreign.tenantId = "other-tenant";
    assert(warehouses.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { warehouses.get(foreign, wh.id); }));

    // free lifecycle with terminal state; a blocked warehouse freezes its objects
    warehouses.update(clerk, wh.id, j(`{"status":"blocked"}`));
    assert(throws!ConflictException(() { bins.update(clerk, bin.id, j(`{"aisle":"02"}`)); }));
    warehouses.update(clerk, wh.id, j(`{"status":"active"}`));
    assert(bins.update(clerk, bin.id, j(`{"aisle":"02"}`)).aisle == "02");
    warehouses.update(clerk, other.id, j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { warehouses.update(clerk, other.id, j(`{"status":"active"}`)); }));

    // overview tiles follow the launchpad order
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "warehouses");
    assert(overview["tiles"].length == 10);
}

// Inbound: goods receipt → door stock → putaway task (strategy) → confirmation → putaway completed
unittest {
    auto c = testContainer();
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto l = buildLayout(c, clerk);
    auto inbound = c.useCase!InboundDelivery;

    auto d = inbound.create(clerk, Json(["deliveryNumber": Json("ASN-1"), "warehouseId": Json(l.wh.id),
        "productId": Json(l.product.id), "expectedQuantity": Json(80), "doorBinId": Json(l.door.id)]));
    assert(d.unit == "BAG");                                             // from the product master
    assert(throws!ConflictException(() { inbound.update(clerk, d.id, j(`{"status":"received"}`)); }));   // no skipping
    inbound.update(clerk, d.id, j(`{"status":"arrived"}`));
    inbound.update(clerk, d.id, j(`{"status":"unloading"}`));
    // received needs a quantity within the over-delivery tolerance (10 %)
    assert(throws!ValidationException(() { inbound.update(clerk, d.id, j(`{"status":"received"}`)); }));
    assert(throws!ValidationException(() { inbound.update(clerk, d.id, j(`{"status":"received","receivedQuantity":90}`)); }));
    d = inbound.update(clerk, d.id, j(`{"status":"received","receivedQuantity":80}`));
    assert(d.goodsReceiptBy == "clerk" && d.goodsReceiptAt.length);
    assert(stockIn(c, l.door.id, l.product.id) == 80);

    // the putaway strategy picks the first rack bin of storage type 0010 with room
    auto tasks = c.repository!WarehouseTask.findAll(defaultTenant);
    assert(tasks.length == 1);
    auto t = tasks[0];
    assert(t.processType == ProcessType.putaway && t.sourceBinId == l.door.id && t.destinationBinId == l.rack1.id);
    assert(t.quantity == 80 && t.createdBy == "system");

    auto confirmed = c.useCase!WarehouseTask.update(clerk, t.id, j(`{"status":"confirmed"}`));
    assert(confirmed.confirmedBy == "clerk" && confirmed.confirmedQuantity == 80);
    assert(stockIn(c, l.door.id, l.product.id) == 0);
    assert(stockIn(c, l.rack1.id, l.product.id) == 80);
    assert(inbound.get(clerk, d.id).status == InboundStatus.putawayCompleted);
    // confirmed tasks are immutable; re-saving unchanged is fine
    assert(throws!ConflictException(() { c.useCase!WarehouseTask.update(clerk, t.id, j(`{"quantity":70}`)); }));
    c.useCase!WarehouseTask.update(clerk, t.id, Json.emptyObject);

    // a second receipt does not fit into rack1 (80 + 50 > 100) → rack2
    auto d2 = inbound.create(clerk, Json(["deliveryNumber": Json("ASN-2"), "warehouseId": Json(l.wh.id),
        "productId": Json(l.product.id), "expectedQuantity": Json(50), "receivedQuantity": Json(50),
        "status": Json("received")]));
    auto second = c.repository!WarehouseTask.findAll(defaultTenant).filter!(x => x.inboundDeliveryId == d2.id).array;
    assert(second.length == 1 && second[0].destinationBinId == l.rack2.id && second[0].sourceBinId == "");
}

// Task rules: bin blocking, stock availability, capacity, resources
unittest {
    auto c = testContainer();
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto l = buildLayout(c, clerk);
    auto tasks = c.useCase!WarehouseTask;
    c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.rack1.id),
        "productId": Json(l.product.id), "quantity": Json(30)]));

    Json move(double qty, string from, string to) {
        return Json(["warehouseId": Json(l.wh.id), "processType": Json("internalMove"), "productId": Json(l.product.id),
            "quantity": Json(qty), "sourceBinId": Json(from), "destinationBinId": Json(to)]);
    }

    // not enough stock to confirm
    auto t = tasks.create(clerk, move(40, l.rack1.id, l.rack2.id));
    assert(throws!ConflictException(() { tasks.update(clerk, t.id, j(`{"status":"confirmed"}`)); }));
    // partial confirmation within the available stock
    t = tasks.update(clerk, t.id, j(`{"status":"confirmed","confirmedQuantity":30}`));
    assert(stockIn(c, l.rack1.id, l.product.id) == 0 && stockIn(c, l.rack2.id, l.product.id) == 30);

    // capacity of the destination bin
    c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.bulk.id),
        "productId": Json(l.product.id), "quantity": Json(500)]));
    auto big = tasks.create(clerk, move(80, l.bulk.id, l.rack2.id));
    assert(throws!ConflictException(() { tasks.update(clerk, big.id, j(`{"status":"confirmed"}`)); }));
    tasks.update(clerk, big.id, j(`{"status":"cancelled"}`));

    // blocked bins
    c.useCase!StorageBin.update(clerk, l.rack1.id, j(`{"status":"blockedPutaway","blockReason":"damage"}`));
    assert(throws!ConflictException(() { tasks.create(clerk, move(5, l.bulk.id, l.rack1.id)); }));
    c.useCase!StorageBin.update(clerk, l.bulk.id, j(`{"status":"blockedRemoval"}`));
    assert(throws!ConflictException(() { tasks.create(clerk, move(5, l.bulk.id, l.rack2.id)); }));

    // resources in maintenance cannot take tasks
    auto r = c.useCase!Resource.create(clerk, Json(["name": Json("FL-1"), "warehouseId": Json(l.wh.id),
        "resourceType": Json("forklift"), "status": Json("maintenance")]));
    auto payload = move(5, l.rack2.id, l.staging.id);
    payload["resourceId"] = r.id;
    assert(throws!ConflictException(() { tasks.create(clerk, payload); }));
}

// Outbound: FIFO picking tasks, picking progress, goods issue gate, supervisor posting
unittest {
    auto c = testContainer();
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto supervisor = login(c, "supervisor", "DemoUser12345");
    auto l = buildLayout(c, clerk);
    auto stock = c.useCase!StockItem;
    stock.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.rack2.id), "productId": Json(l.product.id),
        "quantity": Json(40), "goodsReceiptDate": Json("2026-11-01")]));
    stock.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.rack1.id), "productId": Json(l.product.id),
        "quantity": Json(50), "goodsReceiptDate": Json("2026-10-01")]));

    auto outbound = c.useCase!OutboundDelivery;
    auto d = outbound.create(clerk, Json(["deliveryNumber": Json("800001"), "warehouseId": Json(l.wh.id),
        "productId": Json(l.product.id), "requestedQuantity": Json(70), "stagingBinId": Json(l.staging.id)]));
    assert(throws!ValidationException(() { outbound.update(clerk, d.id, j(`{"pickedQuantity":71}`)); }));
    outbound.update(clerk, d.id, j(`{"status":"picking"}`));

    // FIFO: oldest quant (rack1, October) first, the rest from rack2
    auto tasks = c.repository!WarehouseTask.findAll(defaultTenant).filter!(t => t.outboundDeliveryId == d.id).array;
    assert(tasks.length == 2);
    auto first = tasks.canFind!(t => t.sourceBinId == l.rack1.id && t.quantity == 50);
    auto second = tasks.canFind!(t => t.sourceBinId == l.rack2.id && t.quantity == 20);
    assert(first && second);
    assert(tasks[0].destinationBinId == l.staging.id);

    // gate: open tasks and nothing picked
    auto r = c.operations.readiness(clerk, d.id);
    assert(!r.ready && r.blockers == ["gate.openTasks", "gate.notPicked"]);

    foreach (t; tasks)
        c.useCase!WarehouseTask.update(clerk, t.id, j(`{"status":"confirmed"}`));
    d = outbound.get(clerk, d.id);
    assert(d.pickedQuantity == 70 && d.status == OutboundStatus.picked);
    assert(stockIn(c, l.staging.id, l.product.id) == 70 && stockIn(c, l.rack1.id, l.product.id) == 0);

    // an unpacked handling unit blocks the goods issue
    auto hu = c.useCase!HandlingUnit.create(clerk, Json(["huNumber": Json("340000000000000017"), "warehouseId": Json(l.wh.id),
        "storageBinId": Json(l.staging.id), "outboundDeliveryId": Json(d.id)]));
    outbound.update(clerk, d.id, j(`{"status":"loaded"}`));
    assert(throws!AccessDeniedException(() { outbound.update(clerk, d.id, j(`{"status":"goodsIssued"}`)); }));
    try {
        outbound.update(supervisor, d.id, j(`{"status":"goodsIssued"}`));
        assert(false);
    } catch (EwmException e) {
        assert(e.kind == ErrorKind.conflict && e.messageKey == "error.goodsIssueGate");
        assert(e.fieldErrors.length == 1 && e.fieldErrors[0].messageKey == "gate.unpackedHandlingUnits");
    }
    c.useCase!HandlingUnit.update(clerk, hu.id, j(`{"status":"packed"}`));
    assert(c.operations.readiness(clerk, d.id).ready);

    d = outbound.update(supervisor, d.id, j(`{"status":"goodsIssued"}`));
    assert(d.goodsIssueBy == "supervisor");
    assert(stockIn(c, l.staging.id, l.product.id) == 0);
    assert(c.useCase!HandlingUnit.get(clerk, hu.id).status == HandlingUnitStatus.shipped);
    assert(throws!ConflictException(() { outbound.update(supervisor, d.id, j(`{"status":"cancelled"}`)); }));
}

// Physical inventory: book snapshot, reason for differences, supervisor posting adjusts the stock
unittest {
    auto c = testContainer();
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto supervisor = login(c, "supervisor", "DemoUser12345");
    auto l = buildLayout(c, clerk);
    c.useCase!StockItem.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.rack1.id),
        "productId": Json(l.product.id), "quantity": Json(25)]));

    auto counts = c.useCase!PhysicalInventory;
    auto doc = counts.create(clerk, Json(["warehouseId": Json(l.wh.id), "storageBinId": Json(l.rack1.id),
        "productId": Json(l.product.id), "bookQuantity": Json(999)]));
    assert(doc.bookQuantity == 25);                                       // system snapshot, client value ignored
    doc = counts.update(clerk, doc.id, j(`{"status":"counted","countedQuantity":22}`));
    assert(doc.countedBy == "clerk");
    assert(throws!AccessDeniedException(() { counts.update(clerk, doc.id, j(`{"status":"posted"}`)); }));
    assert(throws!ValidationException(() { counts.update(supervisor, doc.id, j(`{"status":"posted"}`)); }));
    doc = counts.update(supervisor, doc.id, j(`{"status":"posted","differenceReason":"breakage"}`));
    assert(doc.postedBy == "supervisor" && doc.bookQuantity == 25);
    assert(stockIn(c, l.rack1.id, l.product.id) == 22);
    assert(c.useCase!StorageBin.get(clerk, l.rack1.id).lastCountDate.length == 10);
    assert(throws!ConflictException(() { counts.update(supervisor, doc.id, j(`{"countedQuantity":20}`)); }));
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
        c.iam.create(admin, j(`{"username":"clerk","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Planner"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, j(`{"username":"ops","password":"Operator12345","roles":["WarehouseClerk","ShiftSupervisor"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    assert(opsPrincipal.has(Scope.Approve) && !opsPrincipal.has(Scope.Admin));
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["WarehouseClerk", "ShiftSupervisor"]);
}

// Sessions follow the account: resets, role changes, deactivation and password changes take effect at once
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    User clerk;
    assert(c.users.tryFindByUsername("clerk", clerk));
    string token() { return c.authentication.login("clerk", "DemoUser12345").token.token; }
    bool rejected(string t) { return throws!AuthenticationException(() { c.authentication.authenticate(t); }); }

    // role changes apply to tokens that are already issued
    auto t = token();
    assert(!c.authentication.authenticate(t).has(Scope.Approve));
    c.iam.update(admin, clerk.id, j(`{"roles":["ShiftSupervisor"]}`));
    assert(c.authentication.authenticate(t).has(Scope.Approve));

    // "end all sessions" and a password reset invalidate them
    c.iam.update(admin, clerk.id, j(`{"endSessions":true}`));
    assert(rejected(t));
    t = token();
    c.iam.update(admin, clerk.id, j(`{"password":"ResetByAdmin1","mustChangePassword":true}`));
    assert(rejected(t));

    // the reset password only leads to the password change, which replaces the token
    auto first = c.authentication.login("clerk", "ResetByAdmin1");
    assert(first.principal.mustChangePassword);
    assert(throws!ValidationException(() { c.authentication.changePassword(first.principal, "ResetByAdmin1", "ResetByAdmin1"); }));
    assert(throws!ValidationException(() { c.authentication.changePassword(first.principal, "wrong", "OwnSecret2026"); }));
    auto second = c.authentication.changePassword(first.principal, "ResetByAdmin1", "OwnSecret2026");
    assert(!second.principal.mustChangePassword && rejected(first.token.token));
    assert(c.authentication.authenticate(second.token.token).username == "clerk");

    // deactivation
    c.iam.update(admin, clerk.id, j(`{"active":false}`));
    assert(rejected(second.token.token));

    // a session cannot be refreshed beyond its maximum length
    auto viewer = c.authentication.login("viewer", "DemoUser12345").principal;
    auto refreshed = c.authentication.refresh(viewer);
    assert(refreshed.principal.signedInAt == viewer.signedInAt);
    viewer = refreshed.principal;
    viewer.signedInAt -= 13 * 3600;
    assert(throws!AuthenticationException(() { c.authentication.refresh(viewer); }));
}

// Failed sign-ins are limited per client address, whatever user name they try
unittest {
    auto c = testContainer();
    foreach (i; 0 .. 20)
        assert(throws!AuthenticationException(() { c.authentication.login("guess", "whatever", "10.0.0.1"); }));
    assert(throws!RateLimitException(() { c.authentication.login("viewer", "DemoUser12345", "10.0.0.1"); }));
    assert(c.authentication.login("viewer", "DemoUser12345", "10.0.0.2").principal.username == "viewer");
}

// Own profile and the attributes of a user
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto me = c.authentication.updateProfile(viewer, j(`{"displayName":"Veera","email":"veera@example.org","language":"cnr","roles":["Administrator"]}`));
    assert(me.displayName == "Veera" && me.language == "cnr" && me.roles == ["Viewer"]);   // roles are not part of the profile
    assert(c.authentication.profile(viewer).email == "veera@example.org");
    assert(throws!ValidationException(() { c.authentication.updateProfile(viewer, j(`{"language":"xx"}`)); }));
    assert(throws!ValidationException(() { c.authentication.updateProfile(viewer, j(`{"email":"nope"}`)); }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"<b>x</b>","password":"Another12345","roles":["Viewer"]}`));
    }));
    foreach (l; supportedLanguages)
        c.authentication.updateProfile(viewer, Json(["language": Json(l.code)]));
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
    assert(c.useCase!Warehouse.list(admin, ListQuery.init).total == 3);

    static foreach (T; BusinessEntities) {{
        auto uc = c.useCase!T;
        foreach (item; uc.list(admin, ListQuery.init).items) {
            auto errors = validateEntity(item);
            assert(errors.length == 0, T.stringof ~ " " ~ item.id ~ " invalid");
            // re-saving every object passes the reference checks and the cross-aggregate rules
            uc.update(admin, item.id, Json.emptyObject);
        }
    }}

    auto o = c.overview.overview(admin);
    assert(o["alerts"]["openTasks"].get!long == 2);
    assert(o["alerts"]["blockedBins"].get!long == 1);
    assert(o["alerts"]["restrictedStock"].get!long == 1);
    assert(o["alerts"]["countsToPost"].get!long == 1);
    assert(o["alerts"]["resourcesUnavailable"].get!long == 1);
    assert(o["alerts"]["overdueInbound"].get!long >= 1);
    assert(o["alerts"]["expiringStock"].get!long >= 1);
    assert(o["utilization"]["storageBins"].get!long == 8);
    assert(o["deliveries"].length == 3);

    assert(c.operations.readiness(admin, "OBD-0001").ready);
    auto blocked = c.operations.readiness(admin, "OBD-0002");
    assert(!blocked.ready && blocked.blockers == ["gate.openTasks", "gate.underPicked", "gate.unpackedHandlingUnits"]);
}
