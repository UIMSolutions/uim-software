/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique keys, lifecycle
/// rules, correlation of tracking events (documents, processes, out-of-order and unmatched events), follow-ups,
/// overdue monitoring and retention, notifications, central search, the overview, authentication with tenants
/// and lockout, user and role management, multi-tenancy (isolation, onboarding, suspension) and the file storage.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.gtt;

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

/// Time `hours` before now (negative: after now).
private string ago(Container c, double hours) {
    return c.clock.iso(c.clock.nowUnix() - cast(long) (hours * 3600));
}

/// Posts one event and returns its result entry.
private Json post(Container c, const ref Principal p, string type, string object, string id, double hoursAgo, string fields = "") {
    auto e = j(`{"eventType":"` ~ type ~ `","trackedObjectType":"` ~ object ~ `","trackedObjectId":"` ~ id ~ `"`
        ~ (fields.length ? "," ~ fields : "") ~ `}`);
    e["eventTimestamp"] = ago(c, hoursAgo);
    auto r = c.operations.ingest(p, e);
    assert(r["accepted"].get!long == 1, r.toString);
    return r["events"][0];
}

// Generic interactor: authorization per scope, validation, unique numbers, lifecycle and approvals
unittest {
    auto c = testContainer();
    auto carrier = login(c, "carrier");
    auto specialist = login(c, "specialist");
    auto designer = login(c, "designer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");

    auto shipments = c.useCase!Shipment;
    auto s = shipments.create(specialist, j(`{"shipmentNumber":"FR-1","name":"Pumps","carrierName":"DHL",
        "plannedDeparture":"2026-12-01T10:00:00+02:00"}`));
    assert(s.tenantId == defaultTenant && s.createdBy == "specialist" && s.status == ShipmentStatus.created);
    assert(s.plannedDeparture == "2026-12-01T08:00:00Z");                  // stored in UTC
    // without a number the key is the number
    auto auto_ = shipments.create(specialist, j(`{"name":"No number","carrierName":"DHL"}`));
    assert(auto_.shipmentNumber == auto_.id);

    // viewers and carriers read but do not maintain documents
    assert(shipments.list(viewer, ListQuery.init).total == 2);
    assert(throws!AccessDeniedException(() { shipments.create(viewer, j(`{"name":"X","carrierName":"X"}`)); }));
    assert(throws!AccessDeniedException(() { shipments.create(carrier, j(`{"name":"X","carrierName":"X"}`)); }));
    // numbers and keys are unique, keys are checked, references must exist
    assert(throws!ConflictException(() { shipments.create(specialist, j(`{"shipmentNumber":"FR-1","name":"X","carrierName":"X"}`)); }));
    assert(throws!ConflictException(() { shipments.create(specialist, j(`{"id":"` ~ s.id ~ `","name":"X","carrierName":"X"}`)); }));
    assert(throws!ValidationException(() { shipments.create(specialist, j(`{"id":"a/b","name":"X","carrierName":"X"}`)); }));
    assert(throws!ValidationException(() { shipments.create(specialist, j(`{"name":"X","carrierName":"X","originLocationId":"LOC-X"}`)); }));
    // a cancellation is a control tower decision, cancelled documents are sealed
    assert(throws!AccessDeniedException(() { shipments.update(specialist, s.id, j(`{"status":"cancelled"}`)); }));
    assert(shipments.update(manager, s.id, j(`{"status":"cancelled"}`)).status == ShipmentStatus.cancelled);
    assert(throws!ConflictException(() { shipments.update(manager, s.id, j(`{"name":"changed"}`)); }));

    // models are maintained by designers; the activation needs Approve
    auto models = c.useCase!TrackingModel;
    assert(throws!AccessDeniedException(() { models.create(specialist, j(`{"name":"M"}`)); }));
    assert(throws!ValidationException(() { models.create(designer, j(`{"name":"M","expectedEvents":"teleport"}`)); }));
    auto m = models.create(designer, j(`{"name":"Road","version":"2.0","expectedEvents":"departure, arrival"}`));
    assert(m.status == ModelStatus.draft && m.version_ == "2.0");
    assert(throws!AccessDeniedException(() { models.update(designer, m.id, j(`{"status":"active"}`)); }));
    m = models.update(manager, m.id, j(`{"status":"active"}`));
    assert(m.activatedBy == "manager" && m.activatedAt.length);
    assert(throws!ConflictException(() { models.update(manager, m.id, j(`{"status":"draft"}`)); }));
    // "deprecated" is spelled without the underscore outside of D
    m = models.update(manager, m.id, j(`{"status":"deprecated"}`));
    assert(toJson(m)["status"].get!string == "deprecated");
    ListQuery q;
    q.status = "deprecated";
    assert(models.list(viewer, q).total == 1 && models.statusCounts(viewer)["deprecated"] == 1);

    // referenced objects cannot be deleted
    auto l = c.useCase!Location.create(specialist, j(`{"id":"LOC-1","name":"Hamburg","country":"DE"}`));
    auto t = shipments.create(specialist, j(`{"name":"T","carrierName":"X","originLocationId":"LOC-1"}`));
    assert(throws!ConflictException(() { c.useCase!Location.remove(specialist, l.id); }));
    shipments.remove(specialist, t.id);
    c.useCase!Location.remove(specialist, l.id);
}

// Correlation: documents by number, processes by milestones, follow-ups, late and unmatched events
unittest {
    auto c = testContainer();
    auto carrier = login(c, "carrier");
    auto specialist = login(c, "specialist");
    auto designer = login(c, "designer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");

    c.useCase!Location.create(specialist, j(`{"id":"MUC","name":"Munich","country":"DE","latitude":"48.1","longitude":"11.5"}`));
    c.useCase!Location.create(specialist, j(`{"id":"PAR","name":"Paris","country":"FR"}`));
    auto m = c.useCase!TrackingModel.create(designer, j(`{"id":"ROAD","name":"Road","expectedEvents":"departure, arrival, proofOfDelivery",
        "milestones":"departure, arrival, proofOfDelivery"}`));
    c.useCase!SalesOrder.create(specialist, j(`{"id":"SO1","name":"Order","customerId":"C1"}`));
    c.useCase!Shipment.create(specialist, j(`{"id":"S1","shipmentNumber":"FR-1","name":"Pumps","carrierName":"DHL",
        "originLocationId":"MUC","destinationLocationId":"PAR","trackingModelId":"ROAD"}`));
    c.useCase!Delivery.create(specialist, j(`{"id":"D1","name":"Part 1","shipmentId":"S1","salesOrderId":"SO1","destinationLocationId":"PAR"}`));
    c.useCase!Delivery.create(specialist, j(`{"id":"D2","name":"Part 2","salesOrderId":"SO1","destinationLocationId":"PAR"}`));
    assert(throws!ValidationException(() { c.useCase!TrackedProcess.create(specialist,
        j(`{"name":"P","trackingModelId":"ROAD","shipmentIds":"S1,S9"}`)); }));
    c.useCase!TrackedProcess.create(specialist, j(`{"id":"P1","name":"P","trackingModelId":"ROAD","shipmentIds":"S1","deliveryIds":"D1"}`));

    assert(throws!ConflictException(() { c.useCase!Shipment.remove(specialist, "S1"); }));    // used in a delivery and a process
    assert(throws!ConflictException(() { c.useCase!Delivery.remove(specialist, "D1"); }));    // used in a process

    // the departure moves shipment, delivery, order and process
    auto r = post(c, carrier, "departure", "shipment", "FR-1", 10, `"locationId":"MUC"`);
    assert(r["status"].get!string == "correlated" && r["trackedObjectId"].get!string == "S1");
    auto s = c.useCase!Shipment.get(viewer, "S1");
    assert(s.status == ShipmentStatus.inTransit && s.lastLocationId == "MUC" && s.actualDeparture == ago(c, 10));
    assert(c.useCase!Delivery.get(viewer, "D1").status == DeliveryStatus.inTransit);
    assert(c.useCase!Delivery.get(viewer, "D2").status == DeliveryStatus.created);
    assert(c.useCase!SalesOrder.get(viewer, "SO1").status == SalesOrderStatus.shipped);
    auto p = c.useCase!TrackedProcess.get(viewer, "P1");
    assert(p.status == ProcessStatus.inProgress && p.completionPercent == 33 && p.currentMilestone == "departure");
    auto e = c.useCase!TrackingEvent.get(viewer, r["id"].get!string);
    assert(e.objectNumber == "FR-1" && e.latitude == "48.1" && e.reportedBy == "carrier" && e.name == "departure");

    // the final arrival; a position reported late no longer moves the shipment
    post(c, carrier, "arrival", "shipment", "FR-1", 2, `"locationId":"PAR"`);
    post(c, carrier, "locationUpdate", "shipment", "FR-1", 5, `"locationId":"MUC"`);
    s = c.useCase!Shipment.get(viewer, "S1");
    assert(s.status == ShipmentStatus.delivered && s.lastLocationId == "PAR");

    // the order is fulfilled with its last delivery, the process with its last milestone
    post(c, carrier, "proofOfDelivery", "delivery", "D1", 1);
    assert(c.useCase!Delivery.get(viewer, "D1").status == DeliveryStatus.confirmed);
    assert(c.useCase!SalesOrder.get(viewer, "SO1").status == SalesOrderStatus.shipped);
    assert(c.useCase!TrackedProcess.get(viewer, "P1").status == ProcessStatus.completed);
    post(c, carrier, "goodsReceipt", "delivery", "D2", 1);
    auto so = c.useCase!SalesOrder.get(viewer, "SO1");
    assert(so.status == SalesOrderStatus.delivered && so.actualDeliveryDate == ago(c, 1)[0 .. 10]);

    // timeline with the expected events of the model
    auto t = c.operations.timeline!Shipment(viewer, "S1");
    assert(t["eventCount"].get!long == 3 && t["entries"][0]["location"].get!string == "Paris");
    assert(t["expected"].length == 3 && t["expected"][1]["reached"].get!bool && !t["expected"][2]["reached"].get!bool);
    assert(c.operations.timeline!TrackedProcess(viewer, "P1")["eventCount"].get!long == 4);

    // events are evidence
    assert(throws!ConflictException(() { c.useCase!TrackingEvent.update(manager, e.id, j(`{"eventType":"arrival"}`)); }));
    assert(c.useCase!TrackingEvent.update(carrier, e.id, j(`{"description":"Gate 4"}`)).description == "Gate 4");
    assert(throws!AccessDeniedException(() { c.useCase!TrackingEvent.remove(carrier, e.id); }));

    // an unknown object: kept as error and matched as soon as the document exists
    auto lost = post(c, carrier, "departure", "shipment", "FR-2", 3);
    assert(lost["status"].get!string == "error");
    assert(c.operations.reprocess(specialist, lost["id"].get!string).status == EventStatus.error);
    assert(throws!AccessDeniedException(() { c.operations.reprocess(carrier, lost["id"].get!string); }));
    auto late = c.useCase!Shipment.create(specialist, j(`{"shipmentNumber":"FR-2","name":"Late","carrierName":"DHL"}`));
    assert(c.useCase!Shipment.get(viewer, late.id).status == ShipmentStatus.inTransit);
    assert(c.useCase!TrackingEvent.get(viewer, lost["id"].get!string).status == EventStatus.processed);

    // a process created afterwards counts the events its documents already have
    auto p2 = c.useCase!TrackedProcess.create(specialist, j(`{"name":"Later","trackingModelId":"ROAD","shipmentIds":"` ~ late.id ~ `"}`));
    assert(c.useCase!TrackedProcess.get(viewer, p2.id).completionPercent == 33);

    // batches: errors by index, far-future events are refused, the scope is checked
    auto batch = Json.emptyArray;
    batch ~= j(`{"eventType":"departure"}`);
    batch ~= j(`{"eventType":"sensorReading","trackedObjectId":"FR-2"}`);
    batch ~= j(`{"eventType":"arrival","trackedObjectId":"FR-2","eventTimestamp":"2099-01-01T00:00:00Z"}`);
    auto mixed = c.operations.ingest(carrier, batch);
    assert(mixed["accepted"].get!long == 1 && mixed["rejected"].get!long == 2 && mixed["errors"][1]["index"].get!long == 2);
    assert(throws!AccessDeniedException(() { c.operations.ingest(viewer, batch); }));

    // an exception notifies the specialists, not the viewers
    c.notifications.dismissAll(specialist);
    post(c, carrier, "exception", "shipment", "FR-2", 0);
    assert(c.useCase!Shipment.get(viewer, late.id).status == ShipmentStatus.exception);
    auto inbox = c.notifications.inbox(specialist, null);
    assert(inbox["unread"].get!long == 2);                                  // shipment and process
    assert(c.notifications.inbox(viewer, null)["items"].length == 0);
    c.notifications.markRead(specialist, inbox["items"][0]["id"].get!string);
    assert(c.notifications.unreadCount(specialist) == 1);
    c.notifications.dismissAll(specialist);
    assert(c.notifications.inbox(specialist, null)["items"].length == 0);
    assert(c.notifications.inbox(manager, null)["items"].length > 0);       // still there for the others

    // overview and central search
    auto o = c.overview.overview(viewer);
    assert(o["alerts"]["shipmentExceptions"].get!long == 1 && o["metrics"]["activeShipments"].get!long == 1);
    assert(c.overview.attention(viewer)["total"].get!long == 2);
    assert(c.search.search(viewer, "FR-2")["total"].get!long >= 2);
}

// Housekeeping: overdue documents are flagged once, events of finished objects are purged
unittest {
    auto c = testContainer();
    auto carrier = login(c, "carrier");
    auto specialist = login(c, "specialist");
    auto s = c.useCase!Shipment.create(specialist, j(`{"name":"Late","carrierName":"DHL"}`));
    post(c, carrier, "departure", "shipment", s.id, 48);
    c.useCase!Shipment.update(specialist, s.id, j(`{"plannedArrival":"` ~ ago(c, -1) ~ `"}`));
    runHousekeeping(c);
    assert(!c.useCase!Shipment.get(specialist, s.id).overdue);
    auto stored = c.useCase!Shipment.get(specialist, s.id);
    stored.plannedArrival = ago(c, 1);                                      // time passes
    c.repoShipment.save(stored);
    runHousekeeping(c);
    runHousekeeping(c);
    stored = c.useCase!Shipment.get(specialist, s.id);
    assert(stored.overdue && stored.status == ShipmentStatus.delayed);
    assert(c.notifications.inbox(specialist, null)["items"].length == 1);
    ListQuery q;
    q.filters["overdue"] = "true";
    assert(c.useCase!Shipment.list(specialist, q).total == 1);

    auto e = c.repoTrackingEvent.findAll(defaultTenant)[0];
    e.createdAt = "2020-01-01T00:00:00Z";
    c.repoTrackingEvent.save(e);
    runHousekeeping(c);
    assert(c.repoTrackingEvent.findAll(defaultTenant).length == 1);         // still on its way
    c.useCase!Shipment.update(specialist, s.id, j(`{"status":"delivered"}`));
    assert(!c.useCase!Shipment.get(specialist, s.id).overdue);
    c.useCase!Shipment.update(specialist, s.id, j(`{"status":"completed"}`));
    runHousekeeping(c);
    assert(c.repoTrackingEvent.findAll(defaultTenant).length == 0);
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
    assert(throws!GttException(() { c.authentication.login("", "viewer", demoPassword); }));

    // password change checks the current password and the policy
    auto specialist = login(c, "specialist");
    assert(throws!ValidationException(() { c.authentication.changePassword(specialist, "wrong", "NewPassword123"); }));
    assert(throws!ValidationException(() { c.authentication.changePassword(specialist, demoPassword, "short"); }));
    c.authentication.changePassword(specialist, demoPassword, "NewPassword123");
    assert(login(c, "specialist", "NewPassword123").username == "specialist");

    // profile
    User u;
    assert(c.authentication.updateProfile(specialist, "Tina T.", "tina@example.com", "de", u));
    assert(u.displayName == "Tina T." && u.language == "de");
    assert(throws!ValidationException(() { User x; c.authentication.updateProfile(specialist, "Tina", "not-an-email", "en", x); }));
}

// User and role management: custom roles, grantable scopes, last administrator, roles in use
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto specialist = login(c, "specialist");

    assert(throws!AccessDeniedException(() { c.iam.list(specialist); }));
    auto roles = c.roleManagement;
    auto broker = roles.create(admin, j(`{"name":"CustomsBroker","description":"Clears","scopes":["Edit","Report"]}`));
    assert(broker.scopes.canFind("Display") && broker.scopes.canFind("Report"));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"CustomsBroker","scopes":["Edit"]}`)); }));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"Operator","scopes":["TenantAdmin"]}`)); }));
    assert(throws!ValidationException(() { roles.update(admin, broker.id, j(`{"name":"Renamed"}`)); }));

    auto user = c.iam.create(admin, j(`{"username":"broker1","displayName":"Broker","roles":["CustomsBroker"],"password":"BrokerPass123"}`));
    auto brokerLogin = login(c, "broker1", "BrokerPass123");
    assert(brokerLogin.has(Scope.Report) && !brokerLogin.has(Scope.Model));
    // roles still assigned cannot be deleted; built-in roles never
    assert(throws!ConflictException(() { roles.remove(admin, broker.id); }));
    c.iam.update(admin, user.id, j(`{"roles":["Viewer"]}`));
    roles.remove(admin, broker.id);
    assert(throws!GttException(() { roles.remove(admin, "Viewer"); }));

    // the last administrator cannot lock themselves out; PlatformOperator is not grantable in IAM by tenants
    assert(throws!GttException(() { c.iam.update(admin, admin.userId, j(`{"active":false}`)); }));
    // audit log records the changes
    assert(c.iam.auditTrail(admin, 100).length > 0);
}

// Multi-tenancy: isolation, onboarding with a first administrator, user limit, suspension, offboarding
unittest {
    auto c = testContainer();
    auto operator = login(c, "admin", "Bootstrap12345");
    auto specialist = login(c, "specialist");

    // only platform operators of the provider tenant manage tenants
    assert(throws!AccessDeniedException(() { c.tenants.list(specialist); }));
    auto created = c.tenants.create(operator, j(`{"id":"globex","name":"Globex Logistics","maxUsers":2,
        "adminUsername":"admin","adminPassword":"Globex-Secure-26"}`));
    assert(created["id"].get!string == "globex");
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"Globex!","name":"x","adminPassword":"Globex-Secure-26"}`)); }));
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"globex","name":"x","adminPassword":"Globex-Secure-26"}`)); }));

    // the tenant administrator works in its own tenant only
    auto globex = login(c, "admin", "Globex-Secure-26", "globex");
    assert(globex.tenantId == "globex" && globex.has(Scope.Admin) && !globex.has(Scope.TenantAdmin));
    assert(throws!AccessDeniedException(() { c.tenants.list(globex); }));
    c.useCase!Location.create(globex, j(`{"id":"G-1","name":"Globex host","country":"DE"}`));
    c.useCase!Location.create(specialist, j(`{"id":"G-1","name":"Provider host","country":"DE"}`));   // same key, other tenant
    assert(c.useCase!Location.list(globex, ListQuery.init).total == 1);
    assert(c.useCase!Location.list(specialist, ListQuery.init).total == 1);
    auto providerPlace = c.useCase!Location.list(specialist, ListQuery.init).items[0];
    assert(providerPlace.name == "Provider host");
    assert(c.useCase!Location.get(globex, "G-1").name == "Globex host");
    auto own = c.useCase!Location.create(specialist, j(`{"name":"Provider only","country":"DE"}`));
    assert(throws!NotFoundException(() { c.useCase!Location.get(globex, own.id); }));
    c.useCase!Location.remove(specialist, own.id);
    assert(c.search.search(globex, "Provider host")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"specialist","roles":["TrackingSpecialist"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(c.useCase!Location.list(specialist, ListQuery.init).total == 1);
}

// File storage: authorizations per scope, validation, attachments, integrity, audit, tenant isolation
unittest {
    auto c = testContainer();
    auto carrier = login(c, "carrier");
    auto specialist = login(c, "specialist");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    auto files = c.files;

    FileUpload up(string name, string content, string set = "", string id = "") {
        return FileUpload(name, "text/plain", cast(const(ubyte)[]) content, "", set, id);
    }

    // viewers only read; carriers (Report) and specialists (Edit) upload
    assert(throws!AccessDeniedException(() { files.upload(viewer, up("x.txt", "x")); }));
    auto f = files.upload(specialist, up("C:\\freight\\cmr.txt", "consignment note"));
    assert(f.name == "cmr.txt" && f.size == 16 && f.createdBy == "specialist" && f.sha256.length == 64);
    StoredFile meta;
    assert(cast(string) files.download(viewer, f.id, meta) == "consignment note" && meta.id == f.id);
    assert(files.list(viewer, "", "", "CMR").length == 1 && files.list(viewer, "", "", "nothing").length == 0);

    // empty, nameless, attached to a missing object or to something that is not a business object
    assert(throws!ValidationException(() { files.upload(specialist, up("e.txt", "")); }));
    assert(throws!ValidationException(() { files.upload(specialist, up("..", "x")); }));
    assert(throws!ValidationException(() { files.upload(specialist, up("a.txt", "x", "shipments", "missing")); }));
    assert(throws!ValidationException(() { files.upload(specialist, up("a.txt", "x", "users", "U1")); }));

    // the carrier attaches the proof of delivery to a shipment
    auto s = c.useCase!Shipment.create(specialist, j(`{"name":"Pumps","carrierName":"DHL"}`));
    auto pod = files.upload(carrier, up("pod.txt", "signed", "shipments", s.id));
    assert(files.list(viewer, "shipments", s.id).length == 1 && files.list(viewer, "shipments", "other").length == 0);

    // own files may be changed and deleted, files of others only with Approve
    assert(files.describe(carrier, pod.id, "Signed by Smith").description == "Signed by Smith");
    assert(throws!AccessDeniedException(() { files.remove(specialist, pod.id); }));
    assert(throws!AccessDeniedException(() { files.remove(viewer, pod.id); }));
    assert(ManageFilesUseCase.mayChange(manager, pod) && !ManageFilesUseCase.mayChange(specialist, pod));
    files.remove(manager, pod.id);
    assert(throws!NotFoundException(() { files.get(viewer, pod.id); }));

    auto admin = login(c, "admin", "Bootstrap12345");
    auto trail = c.iam.auditTrail(admin, 100);
    foreach (action; ["file.upload", "file.download", "file.delete"])
        assert(trail.canFind!(e => e.action == action), action);

    // other tenants see nothing
    auto acme = login(c, "specialist", demoPassword, "acme");
    assert(files.list(acme).length == 0);
    assert(throws!NotFoundException(() { files.get(acme, f.id); }));
    assert(files.usage(viewer).files == 1 && files.usage(viewer).bytes == 16);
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
    auto carrier = login(c, "carrier");
    auto mb = new ubyte[1 << 20];
    assert(throws!ValidationException(() { c.files.upload(carrier, FileUpload("big.bin", "", new ubyte[(1 << 20) + 1])); }));
    c.files.upload(carrier, FileUpload("a.bin", "", mb));
    c.files.upload(carrier, FileUpload("b.bin", "", mb));
    assert(throws!ConflictException(() { c.files.upload(carrier, FileUpload("c.bin", "", [1])); }));
}

// The web UI is translated: shell, entities, values, administration, files and help
unittest {
    auto m = new MessageCatalogs;
    foreach (key; ["ui.signIn", "group.tracking", "entity.shipments", "value.inTransit", "admin.matrix", "files.upload",
            "help.shipments.p1", "scope.Report", "alert.overdueShipments"])
        assert(m.text("en", key) != key && m.text("de", key) != key && m.text("en", key) != m.text("de", key), key);
}
