/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation, referential
/// integrity, unique keys, lifecycle rules, requisition release and conversion, purchase order release and
/// defaults from the info record, goods receipts with stock postings, over-delivery tolerance, returns,
/// reversals, closing, the overview, notifications, central search, profile, authentication lockout and IAM.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.siem;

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

private Json obj(Json[string] fields) {
    return Json(fields);
}

/// Organization and master data: a plant with two storage locations (one blocked), a second plant, steel
/// with a vendor and a plant-specific info record.
private struct MasterData {
    Plant hamburg, munich;
    StorageLocation rawMaterials, blockedHall, munichMain;
    Material steel;
    Vendor nordic;
    PurchasingInfoRecord price;
}

private MasterData buildMasterData(Container c, const ref Principal buyer) {
    MasterData m;
    m.hamburg = c.useCase!Plant.create(buyer, j(`{"plantCode":"1000","name":"Hamburg","purchasingOrg":"P100","country":"DE"}`));
    m.munich = c.useCase!Plant.create(buyer, j(`{"plantCode":"1100","name":"Munich","purchasingOrg":"P200"}`));
    m.rawMaterials = c.useCase!StorageLocation.create(buyer, obj(["storageLocationCode": Json("0001"),
        "name": Json("Raw materials"), "plantId": Json(m.hamburg.id)]));
    m.blockedHall = c.useCase!StorageLocation.create(buyer, obj(["storageLocationCode": Json("0009"),
        "name": Json("Old hall"), "plantId": Json(m.hamburg.id), "status": Json("blocked")]));
    m.munichMain = c.useCase!StorageLocation.create(buyer, obj(["storageLocationCode": Json("0001"),
        "name": Json("Main"), "plantId": Json(m.munich.id)]));
    m.steel = c.useCase!Material.create(buyer, j(`{"materialNumber":"RM-1000","name":"Steel sheet","baseUnit":"KG",
        "standardPrice":2,"reorderPoint":50,"safetyStock":10}`));
    m.nordic = c.useCase!Vendor.create(buyer, j(`{"vendorNumber":"100001","name":"Nordic Steel","country":"SE"}`));
    m.price = c.useCase!PurchasingInfoRecord.create(buyer, obj(["materialId": Json(m.steel.id),
        "vendorId": Json(m.nordic.id), "plantId": Json(m.hamburg.id), "netPrice": Json(2.5), "currency": Json("SEK"),
        "leadTimeDays": Json(14)]));
    return m;
}

private PurchaseRequisition requisition(Container c, const ref Principal p, const ref MasterData m, double quantity) {
    return c.useCase!PurchaseRequisition.create(p, obj(["materialId": Json(m.steel.id), "plantId": Json(m.hamburg.id),
        "storageLocationId": Json(m.rawMaterials.id), "quantity": Json(quantity), "requiredDate": Json("2026-12-20"),
        "desiredVendorId": Json(m.nordic.id)]));
}

private GoodsReceipt receive(Container c, const ref Principal p, string orderId, double quantity,
    string movement = "goodsReceipt", string stockType = "unrestricted") {
    return c.useCase!GoodsReceipt.create(p, obj(["purchaseOrderId": Json(orderId), "quantity": Json(quantity),
        "movementType": Json(movement), "stockType": Json(stockType)]));
}

private StockItem stockOf(Container c, string materialId, string locationId) {
    foreach (s; c.repository!StockItem.findAll(defaultTenant))
        if (s.materialId == materialId && s.storageLocationId == locationId) return s;
    return StockItem.init;
}

// Generic interactor: authorization, validation, unique keys, references, filters, tenant isolation, overview
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto buyer = login(c, "buyer", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");

    auto plants = c.useCase!Plant;
    auto plant = plants.create(buyer, j(`{"plantCode":"1000","name":"Hamburg","country":"DE"}`));
    assert(plant.id[0 .. 3] == "PL-" && plant.tenantId == defaultTenant && plant.createdBy == "buyer");
    assert(plant.status == PlantStatus.active);

    // viewers read but do not write
    assert(plants.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { plants.create(viewer, j(`{"plantCode":"X","name":"X"}`)); }));

    // field validation collects all errors
    try {
        c.useCase!Material.create(buyer, j(`{"currency":"euro","reorderPoint":-1}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 4); // materialNumber, name, reorderPoint range, currency code
    }
    assert(throws!ValidationException(() { plants.create(buyer, j(`{"plantCode":"Y","name":"Y","country":"DEU"}`)); }));

    // unique business keys; storage location codes are unique per plant
    assert(throws!ConflictException(() { plants.create(buyer, j(`{"plantCode":"1000","name":"Twin"}`)); }));
    auto plant2 = plants.create(buyer, j(`{"plantCode":"1100","name":"Munich"}`));
    auto locations = c.useCase!StorageLocation;
    locations.create(buyer, obj(["storageLocationCode": Json("0001"), "name": Json("RM"), "plantId": Json(plant.id)]));
    assert(throws!ConflictException(() {
        locations.create(buyer, obj(["storageLocationCode": Json("0001"), "name": Json("RM2"), "plantId": Json(plant.id)]));
    }));
    locations.create(buyer, obj(["storageLocationCode": Json("0001"), "name": Json("RM"), "plantId": Json(plant2.id)]));

    // references must exist
    assert(throws!ValidationException(() {
        locations.create(buyer, j(`{"storageLocationCode":"0002","name":"FG","plantId":"PL-NOPE"}`));
    }));

    // filters, search, paging
    ListQuery q;
    q.filters["plantId"] = plant2.id;
    assert(locations.list(buyer, q).total == 1);
    q = ListQuery.init;
    q.search = "munich";
    assert(plants.list(buyer, q).total == 1);
    q = ListQuery.init;
    q.top = 1;
    assert(locations.list(buyer, q).items.length == 1 && locations.list(buyer, q).total == 2);

    // tenant isolation
    Principal foreign = admin;
    foreign.tenantId = "other-tenant";
    assert(plants.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { plants.get(foreign, plant.id); }));

    // discontinued materials are final; vendors are blocked by managers only
    auto old = c.useCase!Material.create(buyer, j(`{"materialNumber":"RM-0900","name":"Old","status":"discontinued"}`));
    assert(throws!ConflictException(() { c.useCase!Material.update(admin, old.id, j(`{"status":"active"}`)); }));
    auto vendor = c.useCase!Vendor.create(buyer, j(`{"vendorNumber":"100001","name":"Acme"}`));
    assert(throws!AccessDeniedException(() { c.useCase!Vendor.update(buyer, vendor.id, j(`{"status":"blocked"}`)); }));

    // overview tiles follow the launchpad order
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "plants");
    assert(overview["tiles"].length == 9);
    assert(throws!AuthenticationException(() { c.overview.overview(Principal.init); }));
}

// Procurement: requisition → release → conversion (defaults from the info record) → order release →
// goods receipts, over-delivery tolerance, returns, reversals, stock adjustment, closing
unittest {
    auto c = testContainer();
    auto buyer = login(c, "buyer", "DemoUser12345");
    auto clerk = login(c, "clerk", "DemoUser12345");
    auto manager = login(c, "manager", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto m = buildMasterData(c, buyer);

    // requisition: number, requester and unit are derived
    auto pr = requisition(c, buyer, m, 100);
    assert(pr.requisitionNumber == pr.id && pr.requestedBy == "buyer" && pr.unit == "KG");
    assert(pr.status == RequisitionStatus.open);
    assert(throws!ValidationException(() {
        c.useCase!PurchaseRequisition.create(buyer, obj(["materialId": Json(m.steel.id), "plantId": Json(m.hamburg.id)]));
    }));   // quantity must be positive

    // only released requisitions are converted; release needs Approve; "converted" only via the action
    assert(throws!ConflictException(() { c.procurement.convertRequisition(buyer, pr.id, Json.emptyObject); }));
    assert(throws!AccessDeniedException(() { c.useCase!PurchaseRequisition.update(buyer, pr.id, j(`{"status":"released"}`)); }));
    assert(throws!ConflictException(() { c.useCase!PurchaseRequisition.update(manager, pr.id, j(`{"status":"converted"}`)); }));
    pr = c.useCase!PurchaseRequisition.update(manager, pr.id, j(`{"status":"released"}`));
    assert(pr.releasedBy == "manager" && pr.releasedAt.length);
    assert(throws!AccessDeniedException(() { c.procurement.convertRequisition(viewer, pr.id, Json.emptyObject); }));

    auto po = c.procurement.convertRequisition(buyer, pr.id, Json.emptyObject);
    assert(po.vendorId == m.nordic.id && po.materialId == m.steel.id && po.quantity == 100 && po.unit == "KG");
    assert(po.netPrice == 2.5 && po.currency == "SEK" && po.netValue == 250);   // from the info record
    assert(po.purchasingOrg == "P100" && po.deliveryDate == "2026-12-20");      // from the plant / requisition
    assert(po.storageLocationId == m.rawMaterials.id && po.requisitionId == pr.id && po.orderNumber == po.id);
    assert(po.status == PurchaseOrderStatus.created);
    pr = c.useCase!PurchaseRequisition.get(buyer, pr.id);
    assert(pr.status == RequisitionStatus.converted && pr.purchaseOrderId == po.id);
    assert(throws!ConflictException(() { c.procurement.convertRequisition(buyer, pr.id, Json.emptyObject); }));

    // goods receipts need a released order; the release needs Approve
    assert(throws!ConflictException(() { receive(c, clerk, po.id, 10); }));
    assert(throws!AccessDeniedException(() { c.useCase!PurchaseOrder.update(buyer, po.id, j(`{"status":"released"}`)); }));
    po = c.useCase!PurchaseOrder.update(manager, po.id, j(`{"status":"released"}`));
    assert(po.releasedBy == "manager");
    assert(throws!ConflictException(() { c.useCase!PurchaseOrder.update(manager, po.id, j(`{"status":"received"}`)); }));

    // first receipt: references from the order, stock created, order partially received
    auto gr1 = receive(c, clerk, po.id, 40);
    assert(gr1.materialId == m.steel.id && gr1.plantId == m.hamburg.id && gr1.storageLocationId == m.rawMaterials.id);
    assert(gr1.unit == "KG" && gr1.postedBy == "clerk" && gr1.postingDate.length == 10 && gr1.documentNumber == gr1.id);
    assert(stockOf(c, m.steel.id, m.rawMaterials.id).unrestrictedQuantity == 40);
    po = c.useCase!PurchaseOrder.get(buyer, po.id);
    assert(po.receivedQuantity == 40 && po.status == PurchaseOrderStatus.partiallyReceived);

    // storage location must be open and belong to the order's plant
    assert(throws!ConflictException(() {
        c.useCase!GoodsReceipt.create(clerk, obj(["purchaseOrderId": Json(po.id), "quantity": Json(1),
            "storageLocationId": Json(m.blockedHall.id)]));
    }));
    assert(throws!ValidationException(() {
        c.useCase!GoodsReceipt.create(clerk, obj(["purchaseOrderId": Json(po.id), "quantity": Json(1),
            "storageLocationId": Json(m.munichMain.id)]));
    }));

    // over-delivery tolerance 10 %: 40 + 71 > 110
    assert(throws!ValidationException(() { receive(c, clerk, po.id, 71); }));
    auto gr2 = receive(c, clerk, po.id, 60);
    po = c.useCase!PurchaseOrder.get(buyer, po.id);
    assert(po.receivedQuantity == 100 && po.status == PurchaseOrderStatus.received);
    receive(c, clerk, po.id, 5, "goodsReceipt", "qualityInspection");     // still within the tolerance
    auto stock = stockOf(c, m.steel.id, m.rawMaterials.id);
    assert(stock.unrestrictedQuantity == 100 && stock.qualityInspectionQuantity == 5);

    // returns reduce stock and received quantity
    assert(throws!ValidationException(() { receive(c, clerk, po.id, 200, "returnToVendor"); }));
    receive(c, clerk, po.id, 10, "returnToVendor");
    assert(stockOf(c, m.steel.id, m.rawMaterials.id).unrestrictedQuantity == 90);
    po = c.useCase!PurchaseOrder.get(buyer, po.id);
    assert(po.receivedQuantity == 95 && po.status == PurchaseOrderStatus.partiallyReceived);

    // posted receipts are immutable; reversal needs Approve and a reason
    auto receipts = c.useCase!GoodsReceipt;
    assert(throws!ConflictException(() { receipts.update(manager, gr1.id, j(`{"quantity":41}`)); }));
    assert(throws!AccessDeniedException(() { receipts.update(clerk, gr1.id, j(`{"status":"reversed","reversalReason":"x"}`)); }));
    assert(throws!ValidationException(() { receipts.update(manager, gr1.id, j(`{"status":"reversed"}`)); }));
    receipts.update(manager, gr1.id, j(`{"status":"reversed","reversalReason":"Wrong order"}`));
    assert(stockOf(c, m.steel.id, m.rawMaterials.id).unrestrictedQuantity == 50);
    po = c.useCase!PurchaseOrder.get(buyer, po.id);
    assert(po.receivedQuantity == 55);

    // a reversal needs the stock it takes away (after an inventory adjustment to 10)
    auto adjusted = c.useCase!StockItem.update(clerk, stock.id, j(`{"unrestrictedQuantity":10}`));
    assert(adjusted.unrestrictedQuantity == 10 && adjusted.lastMovementAt.length);
    assert(throws!ConflictException(() {
        receipts.update(manager, gr2.id, j(`{"status":"reversed","reversalReason":"Counted twice"}`));
    }));
    // one stock item per material and location
    assert(throws!ConflictException(() {
        c.useCase!StockItem.create(clerk, obj(["materialId": Json(m.steel.id), "plantId": Json(m.hamburg.id),
            "storageLocationId": Json(m.rawMaterials.id)]));
    }));

    // the ordered quantity cannot drop below the received quantity; system quantities cannot be typed in
    assert(throws!ValidationException(() { c.useCase!PurchaseOrder.update(buyer, po.id, j(`{"quantity":50}`)); }));
    po = c.useCase!PurchaseOrder.update(buyer, po.id, j(`{"receivedQuantity":999,"notes":"x"}`));
    assert(po.receivedQuantity == 55 && po.notes == "x");

    // material stock overview
    auto ms = c.procurement.materialStock(viewer, m.steel.id);
    assert(ms["unrestrictedQuantity"].get!double == 10 && ms["qualityInspectionQuantity"].get!double == 5);
    assert(ms["totalQuantity"].get!double == 15 && ms["belowReorderPoint"].get!bool);
    assert(ms["openOrderQuantity"].get!double == 45 && ms["locations"].length == 1);

    // closing needs Approve and closes the requisition; closed orders are sealed
    assert(throws!AccessDeniedException(() { c.useCase!PurchaseOrder.update(buyer, po.id, j(`{"status":"closed"}`)); }));
    c.useCase!PurchaseOrder.update(manager, po.id, j(`{"status":"closed"}`));
    assert(c.useCase!PurchaseRequisition.get(buyer, pr.id).status == RequisitionStatus.closed);
    assert(throws!ConflictException(() { c.useCase!PurchaseOrder.update(manager, po.id, j(`{"notes":"late"}`)); }));
    assert(throws!ConflictException(() { receive(c, clerk, po.id, 1); }));

    // a cancelled order releases its requisition for a new conversion
    auto pr2 = requisition(c, buyer, m, 20);
    c.useCase!PurchaseRequisition.update(manager, pr2.id, j(`{"status":"released"}`));
    auto po2 = c.procurement.convertRequisition(buyer, pr2.id, j(`{"netPrice":3,"deliveryDate":"2027-01-15"}`));
    assert(po2.netPrice == 3 && po2.netValue == 60 && po2.deliveryDate == "2027-01-15");
    c.useCase!PurchaseOrder.update(buyer, po2.id, j(`{"status":"cancelled"}`));
    pr2 = c.useCase!PurchaseRequisition.get(buyer, pr2.id);
    assert(pr2.status == RequisitionStatus.released && pr2.purchaseOrderId == "");

    // blocked vendors receive no orders; without a vendor the conversion asks for one
    c.useCase!Vendor.update(manager, m.nordic.id, j(`{"status":"blocked"}`));
    assert(throws!ConflictException(() { c.procurement.convertRequisition(buyer, pr2.id, Json.emptyObject); }));
    auto pr3 = c.useCase!PurchaseRequisition.create(buyer, obj(["materialId": Json(m.steel.id),
        "plantId": Json(m.munich.id), "quantity": Json(5)]));
    c.useCase!PurchaseRequisition.update(manager, pr3.id, j(`{"status":"released"}`));
    try {
        c.procurement.convertRequisition(buyer, pr3.id, Json.emptyObject);
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors[0].field == "vendorId");
    }

    // overview and notifications
    auto o = c.overview.overview(viewer);
    assert(o["alerts"]["belowReorderPoint"].get!long == 1);
    assert(o["alerts"]["requisitionsToConvert"].get!long == 2);
    assert(o["alerts"]["stockInQualityInspection"].get!long == 1);
    assert(o["alerts"]["blockedVendors"].get!long == 1);
    assert(o["reorder"].length == 1 && o["reorder"][0]["materialNumber"].get!string == "RM-1000");
    assert(o["performance"]["receiptsToday"].get!long == 3 && o["performance"]["returnsToday"].get!long == 1);
    auto n = c.overview.notifications(viewer);
    assert(n["items"][0]["key"].get!string == "belowReorderPoint");     // errors first
    assert(n["total"].get!long == 4);                                   // 1 + 2 + 1; blocked vendors are informational
    foreach (item; n["items"].byValue)
        assert(item["severity"].get!string != "Information");
}

// Central search and self-service profile
unittest {
    auto c = testContainer();
    auto buyer = login(c, "buyer", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto m = buildMasterData(c, buyer);

    auto r = c.search.search(viewer, "steel", 5);
    string[] sets;
    foreach (g; r["groups"].byValue) sets ~= g["entitySet"].get!string;
    assert(sets == ["materials", "vendors"]);
    assert(r["groups"][0]["items"][0]["title"].get!string == "RM-1000 · Steel sheet");
    assert(r["groups"][0]["items"][0]["status"].get!string == "active");
    assert(r["total"].get!long == 2);
    assert(c.search.search(viewer, "   ", 5)["groups"].length == 0);
    assert(throws!AuthenticationException(() { c.search.search(Principal.init, "steel", 5); }));

    User u;
    assert(c.authentication.updateProfile(buyer, " Bea Buyer ", "bea@example.com", "de", u));
    assert(u.displayName == "Bea Buyer" && u.email == "bea@example.com" && u.language == "de" && u.passwordHash is null);
    try {
        c.authentication.updateProfile(buyer, "", "not-an-email", "fr", u);
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 3);
    }
    // the refreshed token carries the new display name
    assert(c.authentication.refresh(buyer).principal.displayName == "Bea Buyer");
    assert(AuthenticationUseCase.isPlausibleEmail("a.b@c.de") && !AuthenticationUseCase.isPlausibleEmail("a@b"));
}

// Authentication lockout, token revocation, IAM guards, password change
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
        c.iam.create(admin, j(`{"username":"buyer","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Planner"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto lead = c.iam.create(admin, j(`{"username":"lead","password":"Purchasing12345","roles":["Buyer","PurchasingManager"]}`));
    assert(c.iam.list(admin).length == 6);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto leadPrincipal = login(c, "lead", "Purchasing12345");
    assert(leadPrincipal.has(Scope.Approve) && !leadPrincipal.has(Scope.Admin));
    c.authentication.changePassword(leadPrincipal, "Purchasing12345", "NewSecret98765");
    assert(login(c, "lead", "NewSecret98765").username == "lead");
    assert(lead.roles == ["Buyer", "PurchasingManager"]);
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
    assert(c.useCase!Material.list(admin, ListQuery.init).total == 7);
    assert(c.useCase!PurchaseOrder.list(admin, ListQuery.init).total == 6);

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
    assert(o["alerts"]["overdueDeliveries"].get!long >= 2);
    assert(o["alerts"]["belowReorderPoint"].get!long == 2);
    assert(o["alerts"]["ordersToRelease"].get!long == 1);
    assert(o["alerts"]["requisitionsToRelease"].get!long == 2);
    assert(o["alerts"]["requisitionsToConvert"].get!long == 1);
    assert(o["alerts"]["stockInQualityInspection"].get!long == 1);
    assert(o["alerts"]["blockedStock"].get!long == 1);
    assert(o["alerts"]["expiredInfoRecords"].get!long >= 1);
    assert(o["alerts"]["blockedVendors"].get!long == 1);
    assert(o["deliveries"].length == 3);
    assert(o["performance"]["openOrders"].get!long == 4);

    // conversion of the released demo requisition picks the plant-specific info record
    auto po = c.procurement.convertRequisition(admin, "PR-1001", Json.emptyObject);
    assert(po.netPrice == 1.79 && po.netValue == 8950 && po.vendorId == "VEN-NSTEEL" && po.storageLocationId == "SL-1000-RM");
}
