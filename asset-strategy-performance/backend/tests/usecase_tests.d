/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique numbers, lifecycle
/// rules and release locks, BOM and structure rules (components, cycles, released components), change control
/// (approval revises, implementation releases), explosion, where-used and impact, overdue monitoring, notifications,
/// central search, the overview, authentication with tenants and lockout, user and role management, multi-tenancy
/// (isolation, onboarding, suspension) and the file storage.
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

/// Moves an object through review into release (manager).
private T release(T)(Container c, const ref Principal manager, string id) {
    c.useCase!T.update(manager, id, j(`{"status":"inReview"}`));
    return c.useCase!T.update(manager, id, j(`{"status":"released"}`));
}

/// A released component product.
private Product releasedPart(Container c, const ref Principal manager, string id) {
    c.useCase!Product.create(manager, j(`{"id":"` ~ id ~ `","name":"Part ` ~ id ~ `","productType":"component"}`));
    return release!Product(c, manager, id);
}

// Generic interactor: authorization per scope, validation, unique numbers, lifecycle, approvals and release locks
unittest {
    auto c = testContainer();
    auto supplier = login(c, "supplier");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");

    auto products = c.useCase!Product;
    auto p = products.create(engineer, j(`{"productNumber":"EB-100","name":"E-Bike City","productType":"finishedGood",
        "gtin":"4006381333931","validFrom":"2026-12-01"}`));
    assert(p.tenantId == defaultTenant && p.createdBy == "engineer" && p.status == ProductStatus.inDesign);
    auto auto_ = products.create(engineer, j(`{"name":"No number"}`));
    assert(auto_.productNumber == auto_.id && auto_.id[0 .. 4] == "PRD-");

    // viewers and collaborators read but do not maintain engineering data
    assert(products.list(viewer, ListQuery.init).total == 2);
    assert(throws!AccessDeniedException(() { products.create(viewer, j(`{"name":"X"}`)); }));
    assert(throws!AccessDeniedException(() { products.create(supplier, j(`{"name":"X"}`)); }));
    // numbers and keys are unique, keys are checked, values are validated, references must exist
    assert(throws!ConflictException(() { products.create(engineer, j(`{"productNumber":"EB-100","name":"X"}`)); }));
    assert(throws!ConflictException(() { products.create(engineer, j(`{"id":"` ~ p.id ~ `","name":"X"}`)); }));
    assert(throws!ValidationException(() { products.create(engineer, j(`{"id":"a/b","name":"X"}`)); }));
    assert(throws!ValidationException(() { products.create(engineer, j(`{"name":"X","gtin":"4006381333932"}`)); }));
    assert(throws!ValidationException(() { products.create(engineer, j(`{"name":"X","validFrom":"2026-12-09","validTo":"2026-12-01"}`)); }));
    assert(throws!ValidationException(() { c.useCase!BillOfMaterial.create(engineer, j(`{"name":"X","productId":"PRD-X"}`)); }));
    // a new object cannot start released without the Approve scope
    assert(throws!AccessDeniedException(() { products.create(engineer, j(`{"name":"X","status":"released"}`)); }));

    // lifecycle: no skipping, releasing is a decision, an assembled product needs a released BOM
    assert(throws!ConflictException(() { products.update(engineer, p.id, j(`{"status":"released"}`)); }));
    products.update(engineer, p.id, j(`{"status":"inReview"}`));
    assert(throws!AccessDeniedException(() { products.update(engineer, p.id, j(`{"status":"released"}`)); }));
    assert(throws!ValidationException(() { products.update(manager, p.id, j(`{"status":"released"}`)); }));

    // components must exist; the list is stored in canonical form
    auto boms = c.useCase!BillOfMaterial;
    products.create(engineer, j(`{"id":"FRAME","name":"Frame","productType":"component"}`));
    releasedPart(c, manager, "WHEEL");
    assert(throws!ValidationException(() { boms.create(engineer, j(`{"name":"X","productId":"` ~ p.id ~ `","components":"FRAME:1,MOTOR:1"}`)); }));
    assert(throws!ValidationException(() { boms.create(engineer, j(`{"name":"X","productId":"` ~ p.id ~ `","components":"FRAME:-1"}`)); }));
    auto bom = boms.create(engineer, j(`{"bomNumber":"EBOM-100","name":"E-Bike EBOM","productId":"` ~ p.id ~ `",
        "components":" FRAME : 1 ; WHEEL:2"}`));
    assert(bom.components == "FRAME:1,WHEEL:2" && bom.componentCount == 2 && bom.revision == "A");

    // a BOM is released from released components only
    boms.update(engineer, bom.id, j(`{"status":"inReview"}`));
    assert(throws!ValidationException(() { boms.update(manager, bom.id, j(`{"status":"released"}`)); }));
    release!Product(c, manager, "FRAME");
    bom = boms.update(manager, bom.id, j(`{"status":"released"}`));
    assert(bom.releasedBy == "manager" && bom.releasedAt.length);

    // released objects are locked; a revision is a decision and increments the revision
    assert(throws!ConflictException(() { boms.update(engineer, bom.id, j(`{"name":"changed"}`)); }));
    assert(throws!AccessDeniedException(() { boms.update(engineer, bom.id, j(`{"status":"inReview"}`)); }));
    bom = boms.update(manager, bom.id, j(`{"status":"inReview"}`));
    assert(bom.revision == "B");
    bom = boms.update(engineer, bom.id, j(`{"description":"Revised frame"}`));
    bom = boms.update(manager, bom.id, j(`{"status":"released"}`));
    p = products.update(manager, p.id, j(`{"status":"released"}`));
    assert(p.status == ProductStatus.released && p.releasedBy == "manager");

    // no cyclic BOMs, also not indirectly
    assert(throws!ValidationException(() { boms.create(engineer, j(`{"name":"Loop","productId":"WHEEL","components":"` ~ p.id ~ `:1"}`)); }));
    assert(throws!ValidationException(() { boms.create(engineer, j(`{"name":"Self","productId":"FRAME","components":"FRAME:1"}`)); }));

    // products used by released BOMs of alive products are not made obsolete, used products are not deleted
    products.update(manager, "WHEEL", j(`{"status":"phaseOut"}`));
    assert(throws!ConflictException(() { products.update(manager, "WHEEL", j(`{"status":"obsolete"}`)); }));
    assert(throws!ConflictException(() { products.remove(engineer, "FRAME"); }));

    // nothing new is added to an obsolete product, which is sealed
    auto old = products.create(engineer, j(`{"name":"Old model"}`));
    assert(throws!AccessDeniedException(() { products.update(engineer, old.id, j(`{"status":"obsolete"}`)); }));
    products.update(manager, old.id, j(`{"status":"obsolete"}`));
    assert(throws!ValidationException(() { boms.create(engineer, j(`{"name":"X","productId":"` ~ old.id ~ `"}`)); }));
    assert(throws!ConflictException(() { products.update(manager, old.id, j(`{"name":"changed"}`)); }));

    // list reports filter by status and by field
    ListQuery q;
    q.status = "released";
    assert(products.list(viewer, q).total == 2 && products.statusCounts(viewer)["released"] == 2);
    q = ListQuery.init;
    q.filters["productType"] = "component";
    assert(products.list(viewer, q).total == 2);
}

// Product structures, specifications, recipes and documents
unittest {
    auto c = testContainer();
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");

    auto bike = c.useCase!Product.create(engineer, j(`{"id":"BIKE","name":"Bike"}`));
    auto other = c.useCase!Product.create(engineer, j(`{"id":"OTHER","name":"Other"}`));
    auto nodes = c.useCase!ProductStructure;
    auto root = nodes.create(engineer, j(`{"id":"N1","name":"Bike","productId":"BIKE"}`));
    auto drive = nodes.create(engineer, j(`{"id":"N2","name":"Drive train","productId":"BIKE","parentNodeId":"N1","nodeType":"module"}`));
    auto motor = nodes.create(engineer, j(`{"id":"N3","name":"Motor","productId":"BIKE","parentNodeId":"N2","nodeType":"part"}`));
    assert(root.level == 0 && drive.level == 1 && motor.level == 2);
    assert(drive.nodeType == NodeType.module_ && toJson(drive)["nodeType"].get!string == "module");
    // a node is never its own ancestor, and the parent belongs to the same product
    assert(throws!ValidationException(() { nodes.update(engineer, "N1", j(`{"parentNodeId":"N3"}`)); }));
    auto foreign = nodes.create(engineer, j(`{"id":"X1","name":"Other root","productId":"OTHER"}`));
    assert(throws!ValidationException(() { nodes.create(engineer, j(`{"name":"Wrong","productId":"BIKE","parentNodeId":"X1"}`)); }));
    // a parent that is still referenced is not deleted
    assert(throws!ConflictException(() { nodes.remove(engineer, "N2"); }));

    // specifications: numeric limits in order
    auto specs = c.useCase!Specification;
    assert(throws!ValidationException(() { specs.create(engineer, j(`{"name":"Rm","productId":"BIKE","property":"Tensile strength","lowerLimit":"500","upperLimit":"450"}`)); }));
    auto spec = specs.create(engineer, j(`{"name":"Rm","productId":"BIKE","property":"Tensile strength","lowerLimit":"450","upperLimit":"550","unit":"MPa"}`));
    assert(spec.specificationNumber == spec.id && spec.id[0 .. 4] == "SPC-");

    // recipes: ingredients exist, a released recipe has ingredients
    auto recipes = c.useCase!Recipe;
    assert(throws!ValidationException(() { recipes.create(engineer, j(`{"name":"Coat","productId":"BIKE","ingredients":"RESIN:2"}`)); }));
    auto resin = c.useCase!Product.create(engineer, j(`{"id":"RESIN","name":"Resin","productType":"rawMaterial","baseUnit":"KG"}`));
    auto empty = recipes.create(engineer, j(`{"name":"Empty","productId":"BIKE"}`));
    recipes.update(engineer, empty.id, j(`{"status":"inReview"}`));
    assert(throws!ValidationException(() { recipes.update(manager, empty.id, j(`{"status":"released"}`)); }));
    auto coat = recipes.create(engineer, j(`{"name":"Coat","productId":"BIKE","ingredients":"RESIN:2.5 kg","yieldValue":10}`));
    assert(coat.ingredientCount == 1 && coat.ingredients == "RESIN:2.5 kg");
    assert(throws!ValidationException(() { recipes.create(engineer, j(`{"name":"Bad","productId":"BIKE","yieldValue":-1}`)); }));

    // documents: the author defaults to the user
    auto doc = c.useCase!Document.create(engineer, j(`{"name":"Frame drawing","productId":"BIKE","documentType":"drawing"}`));
    assert(doc.author == "Erin Product Engineer" && doc.documentNumber == doc.id);

    // where-used over BOMs, recipes and structure nodes
    nodes.update(engineer, "N3", j(`{"componentProductId":"RESIN"}`));
    auto used = c.operations.whereUsed(engineer, "RESIN");
    assert(used["count"].get!long == 2);
}

// Change control: submit with reason, decisions by the change board, approval revises, implementation releases
unittest {
    auto c = testContainer();
    auto supplier = login(c, "supplier");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");

    releasedPart(c, manager, "FRAME");
    releasedPart(c, manager, "WHEEL");
    releasedPart(c, manager, "SPOKE");
    auto p = c.useCase!Product.create(engineer, j(`{"id":"BIKE","productNumber":"EB-100","name":"E-Bike"}`));
    auto boms = c.useCase!BillOfMaterial;
    auto bom = boms.create(engineer, j(`{"id":"BOM-1","name":"Bike EBOM","productId":"BIKE","components":"FRAME:1,WHEEL:2"}`));
    release!BillOfMaterial(c, manager, bom.id);
    auto wheelBom = boms.create(engineer, j(`{"id":"BOM-2","name":"Wheel","productId":"WHEEL","baseQuantity":1,"components":"SPOKE:32"}`));
    auto doc = c.useCase!Document.create(engineer, j(`{"id":"DOC-1","name":"Frame drawing","productId":"BIKE"}`));
    release!Document(c, manager, doc.id);

    // explosion: multi-level with cumulated quantities
    auto x = c.operations.explosion(viewer, "BIKE");
    assert(x["lineCount"].get!long == 3 && x["bomId"].get!string == "BOM-1");
    assert(x["lines"][2]["productId"].get!string == "SPOKE" && x["lines"][2]["level"].get!long == 2);
    assert(x["lines"][2]["totalQuantity"].get!double == 64);
    assert(throws!NotFoundException(() { c.operations.explosion(viewer, "NOPE"); }));

    // collaborators raise change requests; unknown affected objects are rejected
    auto changes = c.useCase!ChangeRequest;
    assert(throws!AccessDeniedException(() { changes.create(viewer, j(`{"name":"X","productId":"BIKE"}`)); }));
    assert(throws!ValidationException(() { changes.create(supplier, j(`{"name":"X","productId":"BIKE","affectedBomIds":"BOM-X"}`)); }));
    auto cr = changes.create(supplier, j(`{"changeNumber":"ECR-100","name":"Stronger frame","productId":"BIKE","priority":"critical",
        "assignedTo":"engineer","affectedBomIds":"BOM-1","affectedDocumentIds":" DOC-1 "}`));
    assert(cr.requestedBy == "supplier" && cr.affectedDocumentIds == "DOC-1");
    assert(c.useCase!Product.get(viewer, "BIKE").openChanges == 1);
    assert(notified(c, engineer, "notification.change.assigned"));

    // objects named by open changes are not deleted
    assert(throws!ConflictException(() { c.useCase!Document.remove(engineer, "DOC-1"); }));

    // impact: affected objects with status and revision
    auto impact = c.operations.impact(viewer, cr.id);
    assert(impact["affectedCount"].get!long == 2 && impact["affected"][0]["status"].get!string == "released");

    // a change is submitted with a reason; the decision is the change board's
    assert(throws!ValidationException(() { changes.update(supplier, cr.id, j(`{"status":"submitted"}`)); }));
    changes.update(supplier, cr.id, j(`{"status":"submitted","reason":"Cracks in field tests"}`));
    assert(notified(c, manager, "notification.change.submitted"));
    assert(throws!AccessDeniedException(() { changes.update(engineer, cr.id, j(`{"status":"approved"}`)); }));
    assert(c.overview.overview(viewer)["alerts"]["criticalChanges"].get!long == 1);

    // approval: the released objects are opened for revision
    cr = changes.update(manager, cr.id, j(`{"status":"approved"}`));
    assert(cr.decidedBy == "manager" && cr.decidedAt.length);
    bom = boms.get(viewer, "BOM-1");
    assert(bom.status == ReleaseStatus.inReview && bom.revision == "B");
    assert(c.useCase!Document.get(viewer, "DOC-1").status == ReleaseStatus.inReview);
    assert(notified(c, supplier, "notification.change.approved"));
    assert(notified(c, engineer, "notification.change.toImplement"));
    boms.update(engineer, "BOM-1", j(`{"components":"FRAME:1,WHEEL:2,SPOKE:4"}`));

    // implementing and cancelling an approved change are not the requester's business
    assert(throws!AccessDeniedException(() { changes.update(supplier, cr.id, j(`{"status":"implemented"}`)); }));
    assert(throws!AccessDeniedException(() { changes.update(engineer, cr.id, j(`{"status":"cancelled"}`)); }));
    assert(throws!AccessDeniedException(() { changes.create(supplier, j(`{"name":"Y","productId":"BIKE","status":"implemented"}`)); }));

    // implementation releases them again (decided by the change board)
    cr = changes.update(engineer, cr.id, j(`{"status":"implemented"}`));
    assert(cr.implementedAt.length);
    bom = boms.get(viewer, "BOM-1");
    assert(bom.status == ReleaseStatus.released && bom.releasedBy == "manager" && bom.components == "FRAME:1,WHEEL:2,SPOKE:4");
    assert(c.useCase!Document.get(viewer, "DOC-1").status == ReleaseStatus.released);
    assert(c.useCase!Product.get(viewer, "BIKE").openChanges == 0);

    // closed changes are sealed
    changes.update(engineer, cr.id, j(`{"status":"closed"}`));
    assert(throws!ConflictException(() { changes.update(manager, cr.id, j(`{"name":"changed"}`)); }));
    assert(throws!ConflictException(() { changes.update(manager, cr.id, j(`{"status":"draft"}`)); }));

    // a rejection goes back to the requester
    auto cr2 = changes.create(supplier, j(`{"name":"Cheaper spokes","productId":"BIKE","reason":"Cost","status":"submitted"}`));
    assert(cr2.status == ChangeStatus.submitted);
    changes.update(manager, cr2.id, j(`{"status":"rejected"}`));
    assert(changes.update(supplier, cr2.id, j(`{"status":"draft"}`)).status == ChangeStatus.draft);

    // overview, search
    auto o = c.overview.overview(viewer);
    assert(o["metrics"]["implementedChanges"].get!long == 1 && o["metrics"]["openChanges"].get!long == 1);
    assert(o["hotspots"].length == 1 && o["hotspots"][0]["productId"].get!string == "BIKE");
    assert(c.search.search(viewer, "EB-100")["total"].get!long >= 1);
    assert(c.search.search(viewer, "Stronger")["total"].get!long == 1);
}

// Collaborations and housekeeping: overdue work items are flagged once and notified, closed threads are purged
unittest {
    auto c = testContainer();
    auto supplier = login(c, "supplier");
    auto engineer = login(c, "engineer");
    auto viewer = login(c, "viewer");
    c.useCase!Product.create(engineer, j(`{"id":"BIKE","name":"E-Bike"}`));

    auto collaborations = c.useCase!Collaboration;
    auto issue = collaborations.create(supplier, j(`{"name":"Paint defects","productId":"BIKE","collaborationType":"qualityIssue",
        "priority":"high","assignedTo":"engineer","dueDate":"2020-01-01"}`));
    assert(issue.overdue);                                                 // derived on save
    assert(notified(c, engineer, "notification.collaboration.assigned"));
    assert(notified(c, engineer, "notification.collaboration.qualityIssue"));
    issue = collaborations.update(engineer, issue.id, j(`{"status":"resolved","resolution":"New primer"}`));
    assert(!issue.overdue && issue.resolvedAt.length);
    assert(notified(c, supplier, "notification.collaboration.resolved"));
    issue = collaborations.update(supplier, issue.id, j(`{"status":"inProgress"}`));
    assert(!issue.resolvedAt.length);                                      // reopened

    // a work item that became overdue meanwhile is flagged and notified once
    ChangeRequest late;
    late.id = "ECR-LATE";
    late.tenantId = defaultTenant;
    late.changeNumber = "ECR-LATE";
    late.name = "Late change";
    late.productId = "BIKE";
    late.assignedTo = "engineer";
    late.dueDate = "2020-01-01";
    c.repository!ChangeRequest.save(late);
    auto result = c.operations.housekeeping(defaultTenant, 365, (TenantId t, string set, string id, string number,
            string name, string assignee) @safe { assert(assignee == "engineer" && number == "ECR-LATE"); });
    assert(result.overdue == 1);
    assert(c.operations.housekeeping(defaultTenant, 365, null).overdue == 0);
    assert(c.useCase!ChangeRequest.get(viewer, "ECR-LATE").overdue);

    // closed collaborations are purged after the retention period
    Collaboration done;
    done.id = "COL-OLD";
    done.tenantId = defaultTenant;
    done.name = "Old review";
    done.productId = "BIKE";
    done.status = CollaborationStatus.closed;
    done.modifiedAt = "2020-01-01T00:00:00Z";
    c.repository!Collaboration.save(done);
    assert(c.operations.housekeeping(defaultTenant, 365, null).purged == 1);
    assert(throws!NotFoundException(() { collaborations.get(viewer, "COL-OLD"); }));

    // attention items of the notification center
    auto attention = c.overview.attention(viewer);
    assert(attention["total"].get!long == 2);                              // overdue change + overdue collaboration
    // notifications: read, dismiss (broadcasts stay for the others)
    auto inbox = c.notifications.inbox(engineer, null);
    c.notifications.markRead(engineer, inbox["items"][0]["id"].get!string);
    assert(c.notifications.unreadCount(engineer) == inbox["unread"].get!long - 1);
    c.notifications.dismissAll(engineer);
    assert(c.notifications.inbox(engineer, null)["items"].length == 0);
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
    auto quality = roles.create(admin, j(`{"name":"SupplierQuality","description":"Supplier quality","scopes":["Collaborate"]}`));
    assert(quality.scopes.canFind("Display") && quality.scopes.canFind("Collaborate"));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"SupplierQuality","scopes":["Edit"]}`)); }));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"Operator","scopes":["TenantAdmin"]}`)); }));
    assert(throws!ValidationException(() { roles.update(admin, quality.id, j(`{"name":"Renamed"}`)); }));

    auto user = c.iam.create(admin, j(`{"username":"sq1","displayName":"Supplier Q","roles":["SupplierQuality"],"password":"SupplierPass123"}`));
    auto sq = login(c, "sq1", "SupplierPass123");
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
    auto products = c.useCase!Product;
    products.create(globex, j(`{"id":"P-1","name":"Globex pump"}`));
    products.create(engineer, j(`{"id":"P-1","name":"Provider pump"}`));   // same key, other tenant
    assert(products.list(globex, ListQuery.init).total == 1);
    assert(products.list(engineer, ListQuery.init).total == 1);
    assert(products.list(engineer, ListQuery.init).items[0].name == "Provider pump");
    assert(products.get(globex, "P-1").name == "Globex pump");
    auto own = products.create(engineer, j(`{"name":"Provider only"}`));
    assert(throws!NotFoundException(() { products.get(globex, own.id); }));
    // references are resolved within the tenant only
    assert(throws!ValidationException(() { c.useCase!BillOfMaterial.create(globex, j(`{"name":"X","productId":"` ~ own.id ~ `"}`)); }));
    products.remove(engineer, own.id);
    assert(c.search.search(globex, "Provider pump")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"engineer","roles":["ProductEngineer"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(products.list(engineer, ListQuery.init).total == 1);
}

// File storage: authorizations per scope, validation, attachments, integrity, audit, tenant isolation
unittest {
    auto c = testContainer();
    auto supplier = login(c, "supplier");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");
    auto files = c.files;

    FileUpload up(string name, string content, string set = "", string id = "") {
        return FileUpload(name, "text/plain", cast(const(ubyte)[]) content, "", set, id);
    }

    // viewers only read; collaborators and engineers upload
    assert(throws!AccessDeniedException(() { files.upload(viewer, up("x.txt", "x")); }));
    auto f = files.upload(engineer, up("C:\\cad\\frame.txt", "frame drawing"));
    assert(f.name == "frame.txt" && f.size == 13 && f.createdBy == "engineer" && f.sha256.length == 64);
    StoredFile meta;
    assert(cast(string) files.download(viewer, f.id, meta) == "frame drawing" && meta.id == f.id);
    assert(files.list(viewer, "", "", "FRAME").length == 1 && files.list(viewer, "", "", "nothing").length == 0);

    // empty, nameless, attached to a missing object or to something that is not a business object
    assert(throws!ValidationException(() { files.upload(engineer, up("e.txt", "")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("..", "x")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("a.txt", "x", "documents", "missing")); }));
    assert(throws!ValidationException(() { files.upload(engineer, up("a.txt", "x", "users", "U1")); }));

    // the supplier attaches a certificate to a document
    c.useCase!Product.create(engineer, j(`{"id":"BIKE","name":"E-Bike"}`));
    auto d = c.useCase!Document.create(engineer, j(`{"name":"Material certificate","productId":"BIKE","documentType":"certificate"}`));
    auto cert = files.upload(supplier, up("cert.txt", "3.1", "documents", d.id));
    assert(files.list(viewer, "documents", d.id).length == 1 && files.list(viewer, "documents", "other").length == 0);

    // own files may be changed and deleted, files of others only with Approve
    assert(files.describe(supplier, cert.id, "EN 10204 3.1").description == "EN 10204 3.1");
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
    assert(files.usage(viewer).files == 1 && files.usage(viewer).bytes == 13);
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
    auto supplier = login(c, "supplier");
    auto mb = new ubyte[1 << 20];
    assert(throws!ValidationException(() { c.files.upload(supplier, FileUpload("big.bin", "", new ubyte[(1 << 20) + 1])); }));
    c.files.upload(supplier, FileUpload("a.bin", "", mb));
    c.files.upload(supplier, FileUpload("b.bin", "", mb));
    assert(throws!ConflictException(() { c.files.upload(supplier, FileUpload("c.bin", "", [1])); }));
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
    assert(c.useCase!Product.list(viewer, ListQuery.init).total > 0);
    auto o = c.overview.overview(viewer);
    assert(o["metrics"]["openChanges"].get!long > 0);
    auto acme = login(c, "engineer", demoPassword, "acme");
    assert(c.useCase!Product.list(acme, ListQuery.init).total > 0);
}

// The web UI is translated: shell, entities, values, administration, files and help
unittest {
    auto m = new MessageCatalogs;
    foreach (key; ["ui.signIn", "group.productData", "entity.products", "value.inReview", "admin.matrix", "files.upload",
            "help.products.p1", "scope.Collaborate", "alert.overdueChanges", "insight.explosion"])
        assert(m.text("en", key) != key && m.text("de", key) != key && m.text("en", key) != m.text("de", key), key);
}
