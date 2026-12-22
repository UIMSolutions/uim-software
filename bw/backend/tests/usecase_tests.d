/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique technical names,
/// object versions (activation with approval and active dependencies, revisions, obsolescence, delete guard),
/// process chain runs and the scheduler, query execution, where-used and lineage, notifications, central search,
/// the overview, authentication with tenants and lockout, user and role management, multi-tenancy (isolation,
/// onboarding, suspension) and the file storage.
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.bw;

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

private string fieldError(scope void delegate() dg) {
    try dg();
    catch (ValidationException e) return e.fieldErrors.length ? e.fieldErrors[0].messageKey : e.messageKey;
    return "";
}

private Json activate() {
    return j(`{"status":"active"}`);
}

/// A complete, active load scenario: data source → transformation → DTP → aDSO, a chain and a provider + query.
private struct Scenario {
    DataSource source;
    DataStoreObject target;
    Transformation transformation;
    DataTransferProcess dtp;
    ProcessChain chain;
    CompositeProvider provider;
    BwQuery query;
}

private Scenario buildScenario(Container c, string endpoint = "ODP_SAPI/2LIS_11_VAITM") {
    auto modeler = login(c, "modeler");
    auto engineer = login(c, "engineer");
    auto analyst = login(c, "analyst");
    auto architect = login(c, "architect");
    Scenario s;
    s.source = c.useCase!DataSource.create(engineer, j(`{"technicalName":"2LIS_11_VAITM","name":"Sales items",
        "sourceSystem":"S4HCLNT100","deltaMethod":"delta"}`));
    auto ep = Json.emptyObject;
    ep["endpoint"] = endpoint;
    s.source = c.useCase!DataSource.update(engineer, s.source.id, ep);
    s.target = c.useCase!DataStoreObject.create(modeler, j(`{"technicalName":"ZSALES_01","name":"Sales"}`));
    s.source = c.useCase!DataSource.update(architect, s.source.id, activate());
    s.target = c.useCase!DataStoreObject.update(architect, s.target.id, activate());
    auto tr = Json.emptyObject;
    tr["technicalName"] = "ZTR_SALES";
    tr["name"] = "Sales mapping";
    tr["sourceId"] = s.source.id;
    tr["targetId"] = s.target.id;
    s.transformation = c.useCase!Transformation.create(engineer, tr);
    s.transformation = c.useCase!Transformation.update(architect, s.transformation.id, activate());
    auto dtp = Json.emptyObject;
    dtp["technicalName"] = "ZDTP_SALES";
    dtp["name"] = "Sales delta";
    dtp["transformationId"] = s.transformation.id;
    s.dtp = c.useCase!DataTransferProcess.create(engineer, dtp);
    s.dtp = c.useCase!DataTransferProcess.update(architect, s.dtp.id, activate());
    auto chain = Json.emptyObject;
    chain["technicalName"] = "zpc_sales";
    chain["name"] = "Sales nightly";
    chain["schedule"] = "daily";
    chain["startTime"] = "02:00";
    chain["notifyUser"] = "engineer";
    auto steps = Json.emptyArray;
    steps ~= Json(s.dtp.id);
    chain["steps"] = steps;
    s.chain = c.useCase!ProcessChain.create(engineer, chain);
    s.chain = c.useCase!ProcessChain.update(architect, s.chain.id, activate());
    auto cp = Json.emptyObject;
    cp["technicalName"] = "ZCP_SALES";
    cp["name"] = "Sales analysis";
    cp["primaryAdsoId"] = s.target.id;
    s.provider = c.useCase!CompositeProvider.create(modeler, cp);
    s.provider = c.useCase!CompositeProvider.update(architect, s.provider.id, activate());
    auto q = Json.emptyObject;
    q["technicalName"] = "ZQ_SALES";
    q["name"] = "Sales by country";
    q["providerId"] = s.provider.id;
    q["rows"] = "0COUNTRY";
    q["columns"] = "0AMOUNT";
    q["variables"] = "VAR_YEAR";
    s.query = c.useCase!BwQuery.create(analyst, q);
    s.query = c.useCase!BwQuery.update(architect, s.query.id, activate());
    return s;
}

// Generic interactor: authorization per scope, validation, technical names, object versions and approvals
unittest {
    auto c = testContainer();
    auto modeler = login(c, "modeler");
    auto analyst = login(c, "analyst");
    auto architect = login(c, "architect");
    auto viewer = login(c, "viewer");

    auto areas = c.useCase!InfoArea;
    auto area = areas.create(modeler, j(`{"technicalName":" zia_sales ","name":"Sales"}`));
    assert(area.technicalName == "ZIA_SALES" && area.status == ObjectStatus.draft && area.createdBy == "modeler");
    assert(area.id.length > 3 && area.id[0 .. 3] == "IA-");
    // unique technical names (case-insensitive), required fields, naming convention, scopes
    assert(throws!ConflictException(() { areas.create(modeler, j(`{"technicalName":"ZIA_Sales","name":"Again"}`)); }));
    assert(fieldError(() { areas.create(modeler, j(`{"name":"No key"}`)); }) == "validation.required");
    assert(fieldError(() { areas.create(modeler, j(`{"technicalName":"ZIA-SALES","name":"Dash"}`)); }) == "validation.technicalName");
    assert(throws!AccessDeniedException(() { areas.create(viewer, j(`{"technicalName":"ZIA_X","name":"x"}`)); }));
    assert(throws!AccessDeniedException(() { areas.create(analyst, j(`{"technicalName":"ZIA_X","name":"x"}`)); }));
    assert(areas.list(viewer, ListQuery.init).total == 1);

    // an InfoObject in a draft area cannot be activated; activation needs Approve
    auto io = Json.emptyObject;
    io["technicalName"] = "0CUSTOMER";
    io["name"] = "Customer";
    io["infoAreaId"] = area.id;
    auto customer = c.useCase!InfoObject.create(modeler, io);
    assert(throws!AccessDeniedException(() { c.useCase!InfoObject.update(modeler, customer.id, activate()); }));
    assert(fieldError(() { c.useCase!InfoObject.update(architect, customer.id, activate()); }) == "validation.dependencyInactive");
    area = areas.update(architect, area.id, activate());
    assert(area.activatedBy == "architect" && area.activatedAt.length);
    customer = c.useCase!InfoObject.update(architect, customer.id, activate());
    assert(customer.status == ObjectStatus.active);
    assert(throws!AccessDeniedException(() { areas.create(modeler, j(`{"technicalName":"ZIA_FAST","name":"x","status":"active"}`)); }));

    // a business change of an active object creates a revision; the modeler may do that without Approve
    customer = c.useCase!InfoObject.update(modeler, customer.id, j(`{"name":"Customer (sold-to)"}`));
    assert(customer.status == ObjectStatus.revised && customer.activatedBy == "architect");
    assert(throws!ConflictException(() { c.useCase!InfoObject.update(architect, customer.id, j(`{"status":"draft"}`)); }));
    customer = c.useCase!InfoObject.update(architect, customer.id, activate());

    // key figure rules: numeric type, unit InfoObject
    auto kf = Json.emptyObject;
    kf["technicalName"] = "0AMOUNT";
    kf["name"] = "Amount";
    kf["infoObjectType"] = "keyFigure";
    kf["dataType"] = "curr";
    kf["unitInfoObjectId"] = customer.id;
    assert(fieldError(() { c.useCase!InfoObject.create(modeler, kf); }) == "validation.unitObject");

    // delete guard and obsolescence guard: the area is still used by an active InfoObject
    assert(throws!ConflictException(() { areas.remove(modeler, area.id); }));
    assert(throws!ConflictException(() { areas.update(architect, area.id, j(`{"status":"obsolete"}`)); }));
    customer = c.useCase!InfoObject.update(architect, customer.id, j(`{"status":"obsolete"}`));
    // obsolete objects are sealed
    assert(throws!ConflictException(() { c.useCase!InfoObject.update(architect, customer.id, j(`{"name":"x"}`)); }));
    area = areas.update(architect, area.id, j(`{"status":"obsolete"}`));
    assert(throws!ConflictException(() { areas.remove(modeler, area.id); }));   // still referenced
    c.useCase!InfoObject.remove(modeler, customer.id);
    areas.remove(modeler, area.id);
    assert(areas.list(viewer, ListQuery.init).total == 0);
}

// Process chains: rules, runs (loads, run logs, record counts), failures with notifications, scheduler
unittest {
    auto c = testContainer();
    auto engineer = login(c, "engineer");
    auto architect = login(c, "architect");
    auto analyst = login(c, "analyst");
    auto s = buildScenario(c);
    assert(s.chain.technicalName == "ZPC_SALES" && s.chain.nextRunAt.length);

    // steps must be existing DTPs, each once; an active chain only runs active DTPs
    auto bad = Json.emptyObject;
    bad["technicalName"] = "ZPC_BAD";
    bad["name"] = "Bad";
    bad["steps"] = j(`["DTP-NOPE"]`);
    assert(fieldError(() { c.useCase!ProcessChain.create(engineer, bad); }) == "validation.reference");
    bad["steps"] = Json([Json(s.dtp.id), Json(s.dtp.id)]);
    assert(fieldError(() { c.useCase!ProcessChain.create(engineer, bad); }) == "validation.stepDuplicate");

    // runs need Integrate
    assert(throws!AccessDeniedException(() { c.operations.runChain(analyst, s.chain.id); }));
    auto result = c.operations.runChain(engineer, s.chain.id);
    assert(result.run.status == RunStatus.succeeded && result.run.runNumber == "RUN-000001");
    assert(result.steps.length == 1 && result.steps[0].records > 0 && result.steps[0].parentRunId == result.run.id);
    auto target = c.useCase!DataStoreObject.get(analyst, s.target.id);
    assert(target.recordCount == result.steps[0].records && target.lastLoadedAt.length);
    auto chain = c.useCase!ProcessChain.get(analyst, s.chain.id);
    assert(chain.lastRunStatus == RunStatus.succeeded && chain.runCount == 1);
    assert(c.useCase!DataTransferProcess.get(analyst, s.dtp.id).lastRunStatus == RunStatus.succeeded);
    // delta loads add up
    auto second = c.operations.runChain(engineer, s.chain.id);
    assert(c.useCase!DataStoreObject.get(analyst, s.target.id).recordCount == target.recordCount + second.steps[0].records);
    assert(c.operations.runsOf(analyst, s.chain.id).length == 4);   // 2 chain runs + 2 step runs
    // the starter is told about the success
    assert(c.notifications.inbox(engineer, null)["items"].byValue.array.canFind!(n =>
        n["messageKey"].get!string == "notification.chainSucceeded"));

    // run logs are sealed once finished
    assert(throws!ConflictException(() { c.useCase!RunLog.update(architect, result.run.id, j(`{"records":1}`)); }));

    // a DTP in a chain cannot be deleted
    assert(throws!ConflictException(() { c.useCase!DataTransferProcess.remove(engineer, s.dtp.id); }));

    // a source without endpoint makes the run fail: integrators and the chain contact are notified
    c.useCase!DataSource.update(engineer, s.source.id, j(`{"endpoint":""}`));
    c.useCase!DataSource.update(architect, s.source.id, activate());
    auto failed = c.operations.runChain(architect, s.chain.id);
    assert(failed.run.status == RunStatus.failed && failed.steps[0].status == RunStatus.failed);
    assert(c.useCase!ProcessChain.get(analyst, s.chain.id).lastRunStatus == RunStatus.failed);
    assert(c.notifications.inbox(engineer, null)["items"].byValue.array.canFind!(n =>
        n["messageKey"].get!string == "notification.chainFailed"));
    assert(c.overview.overview(analyst)["attention"]["failedChains"].get!long == 1);

    // scheduler: due chains run, others wait
    assert(c.operations.runDueChains(c.config.tenancy.providerTenant) == 0);
    chain = c.useCase!ProcessChain.get(analyst, s.chain.id);
    chain.nextRunAt = c.clock.iso(c.clock.nowUnix() - 60);
    c.repoProcessChain.save(chain);
    assert(c.operations.runDueChains(c.config.tenancy.providerTenant) == 1);
    chain = c.useCase!ProcessChain.get(analyst, s.chain.id);
    assert(chain.runCount == 4 && isoToUnix(chain.nextRunAt) > c.clock.nowUnix());

    // draft chains cannot run
    auto draft = Json.emptyObject;
    draft["technicalName"] = "ZPC_DRAFT";
    draft["name"] = "Draft";
    auto d = c.useCase!ProcessChain.create(engineer, draft);
    assert(throws!ConflictException(() { c.operations.runChain(engineer, d.id); }));
    // run log retention keeps recent runs
    assert(c.operations.purgeRuns(c.config.tenancy.providerTenant, 90) == 0);
}

// Query execution, where-used, lineage, search, overview and notifications about activations
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst");
    auto viewer = login(c, "viewer");
    auto modeler = login(c, "modeler");
    auto s = buildScenario(c);

    // all variables are mandatory, viewers cannot execute
    assert(fieldError(() { c.operations.executeQuery(analyst, s.query.id, Json.emptyObject); }) == "validation.variableMissing");
    assert(throws!AccessDeniedException(() { c.operations.executeQuery(viewer, s.query.id, j(`{"variables":{"VAR_YEAR":"2026"}}`)); }));
    auto result = c.operations.executeQuery(analyst, s.query.id, j(`{"variables":{"VAR_YEAR":"2026"},"language":"de"}`));
    assert(result["rows"].length == 6 && result["meta"]["executionMode"].get!string == "simulated");
    assert(result["meta"]["language"].get!string == "DE" && result["runNumber"].get!string.length);
    auto q = c.useCase!BwQuery.get(analyst, s.query.id);
    assert(q.executionCount == 1 && q.lastExecutedAt.length);
    // a revised query stays executable, a draft one not
    c.useCase!BwQuery.update(analyst, s.query.id, j(`{"columns":"0AMOUNT,0QUANTITY"}`));
    assert(c.useCase!BwQuery.get(analyst, s.query.id).status == ObjectStatus.revised);
    c.operations.executeQuery(analyst, s.query.id, j(`{"variables":{"VAR_YEAR":"2025"}}`));
    auto draft = Json.emptyObject;
    draft["technicalName"] = "ZQ_DRAFT";
    draft["name"] = "Draft";
    draft["providerId"] = s.provider.id;
    auto dq = c.useCase!BwQuery.create(analyst, draft);
    assert(throws!ConflictException(() { c.operations.executeQuery(analyst, dq.id, Json.emptyObject); }));

    // where-used of the aDSO: transformation and provider
    auto used = c.operations.whereUsed(viewer, "adsos", s.target.id);
    assert(used["total"].get!long == 2);
    assert(throws!NotFoundException(() { c.operations.whereUsed(viewer, "adsos", "nope"); }));
    assert(throws!NotFoundException(() { c.operations.whereUsed(viewer, "users", "x"); }));

    // lineage of the transformation: uses source and target, used by the DTP and (level 2) the chain
    auto lineage = c.operations.lineage(viewer, "transformations", s.transformation.id);
    bool has(string key, string direction) {
        foreach (n; lineage["nodes"].byValue)
            if (n["key"].get!string == key && n["direction"].get!string == direction) return true;
        return false;
    }
    assert(has("data-sources/" ~ s.source.id, "uses") && has("adsos/" ~ s.target.id, "uses"));
    assert(has("data-transfer-processes/" ~ s.dtp.id, "usedBy") && has("process-chains/" ~ s.chain.id, "usedBy"));
    assert(lineage["edges"].length >= 4);

    // central search over all entity sets
    auto hits = c.search.search(viewer, "zsales");
    assert(hits["total"].get!long >= 1);

    // activations are broadcast to all users of the tenant
    auto inbox = c.notifications.inbox(viewer, null);
    assert(inbox["items"].byValue.array.canFind!(n => n["messageKey"].get!string == "notification.objectActivated"));

    // overview
    auto o = c.overview.overview(viewer);
    assert(o["metrics"]["queriesLast24h"].get!long == 2 && o["metrics"]["objects"].get!long >= 8);
    assert(o["trend"].length == 24 && o["versions"].length == 4 && o["topQueries"].length == 1);
    assert(o["nextRuns"].length == 1);
    assert(c.overview.attention(viewer)["total"].get!long >= 0);
}

// Analysis authorizations: characteristics only, users of the tenant, Admin scope
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto modeler = login(c, "modeler");
    auto architect = login(c, "architect");
    auto ctry = c.useCase!InfoObject.create(modeler, j(`{"technicalName":"0COUNTRY","name":"Country","length":3}`));
    auto amount = c.useCase!InfoObject.create(modeler, j(`{"technicalName":"0AMOUNT","name":"Amount","infoObjectType":"keyFigure","dataType":"dec"}`));
    auto auth = Json.emptyObject;
    auth["technicalName"] = "ZAA_DE";
    auth["name"] = "Germany";
    auth["infoObjectId"] = ctry.id;
    auth["lowValue"] = "DE";
    auth["assignedUsers"] = j(`["analyst"]`);
    assert(throws!AccessDeniedException(() { c.useCase!AnalysisAuthorization.create(architect, auth); }));
    auto created = c.useCase!AnalysisAuthorization.create(admin, auth);
    auth["assignedUsers"] = j(`["ghost"]`);
    assert(fieldError(() { c.useCase!AnalysisAuthorization.update(admin, created.id, auth); }) == "validation.unknownUser");
    auth["assignedUsers"] = j(`["analyst"]`);
    auth["infoObjectId"] = amount.id;
    assert(fieldError(() { c.useCase!AnalysisAuthorization.update(admin, created.id, auth); }) == "validation.authCharacteristic");
}

// Authentication: tenants, lockout, password change, profile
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
    assert(throws!BwException(() { c.authentication.login("", "viewer", demoPassword); }));

    // password change checks the current password and the policy
    auto analyst = login(c, "analyst");
    assert(throws!ValidationException(() { c.authentication.changePassword(analyst, "wrong", "NewPassword123"); }));
    assert(throws!ValidationException(() { c.authentication.changePassword(analyst, demoPassword, "short"); }));
    c.authentication.changePassword(analyst, demoPassword, "NewPassword123");
    assert(login(c, "analyst", "NewPassword123").username == "analyst");

    // profile
    User u;
    assert(c.authentication.updateProfile(analyst, "Alex A.", "alex@example.com", "de", u));
    assert(u.displayName == "Alex A." && u.language == "de");
    assert(throws!ValidationException(() { User x; c.authentication.updateProfile(analyst, "Alex", "not-an-email", "en", x); }));
}

// User and role management: custom roles, grantable scopes, last administrator, roles in use
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto analyst = login(c, "analyst");

    assert(throws!AccessDeniedException(() { c.iam.list(analyst); }));
    auto roles = c.roleManagement;
    auto lead = roles.create(admin, j(`{"name":"ReportingLead","description":"Owns the reporting","scopes":["Analyze","Approve"]}`));
    assert(lead.scopes.canFind("Display") && lead.scopes.canFind("Approve"));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"ReportingLead","scopes":["Edit"]}`)); }));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"Operator","scopes":["TenantAdmin"]}`)); }));
    assert(throws!ValidationException(() { roles.update(admin, lead.id, j(`{"name":"Renamed"}`)); }));

    auto user = c.iam.create(admin, j(`{"username":"lead1","displayName":"Lead","roles":["ReportingLead"],"password":"LeadPass12345"}`));
    auto leadLogin = login(c, "lead1", "LeadPass12345");
    assert(leadLogin.has(Scope.Approve) && leadLogin.has(Scope.Analyze) && !leadLogin.has(Scope.Integrate));
    // roles still assigned cannot be deleted; built-in roles never
    assert(throws!ConflictException(() { roles.remove(admin, lead.id); }));
    c.iam.update(admin, user.id, j(`{"roles":["Viewer"]}`));
    roles.remove(admin, lead.id);
    assert(throws!BwException(() { roles.remove(admin, "Viewer"); }));

    // the last administrator cannot lock themselves out; PlatformOperator is not grantable in IAM by tenants
    assert(throws!BwException(() { c.iam.update(admin, admin.userId, j(`{"active":false}`)); }));
    // audit log records the changes
    assert(c.iam.auditTrail(admin, 100).length > 0);
}

// Multi-tenancy: isolation, onboarding with a first administrator, user limit, suspension, offboarding
unittest {
    auto c = testContainer();
    auto operator = login(c, "admin", "Bootstrap12345");
    auto analyst = login(c, "analyst");
    auto modeler = login(c, "modeler");

    // only platform operators of the provider tenant manage tenants
    assert(throws!AccessDeniedException(() { c.tenants.list(analyst); }));
    auto created = c.tenants.create(operator, j(`{"id":"globex","name":"Globex Analytics","maxUsers":2,
        "adminUsername":"admin","adminPassword":"Globex-Secure-26"}`));
    assert(created["id"].get!string == "globex");
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"Globex!","name":"x","adminPassword":"Globex-Secure-26"}`)); }));
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"globex","name":"x","adminPassword":"Globex-Secure-26"}`)); }));

    // the tenant administrator works in its own tenant only
    auto globex = login(c, "admin", "Globex-Secure-26", "globex");
    assert(globex.tenantId == "globex" && globex.has(Scope.Admin) && !globex.has(Scope.TenantAdmin));
    assert(throws!AccessDeniedException(() { c.tenants.list(globex); }));
    c.useCase!InfoArea.create(globex, j(`{"technicalName":"ZIA_G1","name":"Globex area"}`));
    c.useCase!InfoArea.create(modeler, j(`{"technicalName":"ZIA_G1","name":"Provider area"}`));   // same key, other tenant
    assert(c.useCase!InfoArea.list(globex, ListQuery.init).total == 1);
    assert(c.useCase!InfoArea.list(modeler, ListQuery.init).total == 1);
    auto providerArea = c.useCase!InfoArea.list(modeler, ListQuery.init).items[0];
    assert(throws!NotFoundException(() { c.useCase!InfoArea.get(globex, providerArea.id); }));
    assert(c.search.search(globex, "Provider area")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"analyst","roles":["Analyst"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(c.useCase!InfoArea.list(modeler, ListQuery.init).total == 1);
}

// File storage: authorizations per scope, validation, attachments, quota, integrity, audit, tenant isolation.
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst");
    auto viewer = login(c, "viewer");
    auto architect = login(c, "architect");
    auto engineer = login(c, "engineer");
    auto files = c.files;

    FileUpload up(string name, string content, string set = "", string id = "") {
        return FileUpload(name, "text/plain", cast(const(ubyte)[]) content, "", set, id);
    }

    // contributors (any edit scope) upload, Display only reads
    assert(throws!AccessDeniedException(() { files.upload(viewer, up("x.txt", "x")); }));
    auto f = files.upload(analyst, up("C:\\specs\\auth.log", "Failed password for root"));
    assert(f.name == "auth.log" && f.size == 24 && f.createdBy == "analyst");
    assert(f.sha256 == "18de72db3efce304dea40af461b70ec0363a99d0fae71aa17a08f99f91f62489");
    StoredFile meta;
    assert(cast(string) files.download(viewer, f.id, meta) == "Failed password for root" && meta.id == f.id);
    assert(files.list(viewer).length == 1 && files.list(viewer, "", "", "AUTH").length == 1);
    assert(files.list(viewer, "", "", "nothing").length == 0);

    // validation: empty, nameless, attachment to a missing object or an unknown entity set
    assert(throws!ValidationException(() { files.upload(analyst, up("e.txt", "")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("..", "x")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("a.txt", "x", "data-sources", "missing")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("a.txt", "x", "users", "U1")); }));

    // attachments to a business object
    auto ds = c.useCase!DataSource.create(engineer, j(`{"technicalName":"ZFF_PRICES","name":"Prices","sourceSystem":"FILES","sourceType":"file"}`));
    auto att = files.upload(analyst, up("prices.csv", "material;price", "data-sources", ds.id));
    assert(files.list(viewer, "data-sources", ds.id).length == 1 && files.list(viewer, "data-sources", "other").length == 0);

    // own files: contributors may change and delete them; files of others need Approve
    assert(throws!AccessDeniedException(() { files.remove(engineer, att.id); }));
    assert(files.describe(analyst, att.id, "Price list 2026").description == "Price list 2026");
    assert(ManageFilesUseCase.mayChange(architect, att) && !ManageFilesUseCase.mayChange(engineer, att));
    files.remove(architect, att.id);
    assert(throws!NotFoundException(() { files.get(viewer, att.id); }));

    // audit: upload, download and deletion are recorded
    auto admin = login(c, "admin", "Bootstrap12345");
    auto trail = c.iam.auditTrail(admin, 100);
    assert(trail.canFind!(e => e.action == "file.upload") && trail.canFind!(e => e.action == "file.download")
        && trail.canFind!(e => e.action == "file.delete"));

    // tenant isolation
    auto acme = login(c, "analyst", demoPassword, "acme");
    assert(files.list(acme).length == 0);
    assert(throws!NotFoundException(() { files.get(acme, f.id); }));
    assert(files.usage(analyst).files == 1 && files.usage(analyst).bytes == 24);
}

// File storage limits: largest file and tenant quota.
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
    auto analyst = login(c, "analyst");
    auto mb = new ubyte[1 << 20];
    assert(throws!ValidationException(() { c.files.upload(analyst, FileUpload("big.bin", "", new ubyte[(1 << 20) + 1])); }));
    c.files.upload(analyst, FileUpload("a.bin", "", mb));
    c.files.upload(analyst, FileUpload("b.bin", "", mb));
    assert(throws!ConflictException(() { c.files.upload(analyst, FileUpload("c.bin", "", [1])); }));
}
