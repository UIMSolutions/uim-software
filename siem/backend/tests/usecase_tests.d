/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization per scope, validation, unique keys, lifecycle
/// rules, ingestion and correlation (single event, threshold, threat intelligence), alert assignment and
/// escalation, incident closing, rule dry runs, notifications, central search, the overview, authentication with
/// tenants and lockout, user and role management and multi-tenancy (isolation, onboarding, suspension).
module backend.tests.usecase_tests;

import std.algorithm : canFind, filter;
import std.array : array;
import vibe.data.json : Json, parseJsonString;
import uim.platform.siem;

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

/// Events of a brute-force attack: `n` failed SSH logins from one source, one per minute, starting `from`
/// minutes after a point 30 minutes ago (all within the rule window and the lookback).
private Json bruteForce(Container c, size_t n, size_t from = 0, string source = "203.0.113.9") {
    auto batch = Json.emptyArray;
    immutable start = c.clock.nowUnix() - 30 * 60;
    foreach (i; 0 .. n) {
        auto e = j(`{"message":"Failed password","source":"linux","category":"authentication","eventType":"login",
            "outcome":"failure","username":"root","hostname":"web01"}`);
        e["timestamp"] = c.clock.iso(start + cast(long) (from + i) * 60);
        e["sourceIp"] = source;
        batch ~= e;
    }
    return batch;
}

/// An event at `minutesAgo` before now.
private Json event(Container c, string fields, long minutesAgo = 5) {
    auto e = j(fields);
    e["timestamp"] = c.clock.iso(c.clock.nowUnix() - minutesAgo * 60);
    return e;
}

private Alert[] alertsOf(Container c, const ref Principal p) {
    return c.useCase!Alert.list(p, ListQuery.init).items;
}

// Generic interactor: authorization per scope, validation, unique keys, lifecycle and approvals
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");
    auto viewer = login(c, "viewer");

    auto assets = c.useCase!Asset;
    auto web = assets.create(analyst, j(`{"assetTag":"WEB-01","name":"Web server","ipAddress":"10.0.1.10","criticality":"high"}`));
    assert(web.tenantId == defaultTenant && web.createdBy == "analyst" && web.status == AssetStatus.active);

    // viewers read but do not write
    assert(assets.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { assets.create(viewer, j(`{"assetTag":"X","name":"X"}`)); }));
    // unique business key and IP validation
    assert(throws!ConflictException(() { assets.create(analyst, j(`{"assetTag":"WEB-01","name":"Twin"}`)); }));
    assert(throws!ValidationException(() { assets.create(analyst, j(`{"assetTag":"WEB-02","name":"Bad","ipAddress":"999.1.1.1"}`)); }));
    // decommissioning is a SOC decision (Approve)
    assert(throws!AccessDeniedException(() { assets.update(analyst, web.id, j(`{"status":"decommissioned"}`)); }));

    // rules are maintained by detection engineers; enabling needs Approve
    auto rules = c.useCase!CorrelationRule;
    assert(throws!AccessDeniedException(() { rules.create(analyst, j(`{"ruleCode":"R1","name":"Rule"}`)); }));
    auto rule = rules.create(engineer, j(`{"ruleCode":"AUTH-001","name":"Brute force","ruleType":"threshold",
        "matchCategory":"authentication","matchField":"outcome","matchValue":"failure","groupBy":"sourceIp",
        "threshold":3,"windowSeconds":600,"severity":"high"}`));
    assert(rule.status == RuleStatus.draft);
    assert(throws!AccessDeniedException(() { rules.update(engineer, rule.id, j(`{"status":"enabled"}`)); }));
    assert(rules.update(manager, rule.id, j(`{"status":"enabled"}`)).status == RuleStatus.enabled);
    // invalid transitions are rejected
    assert(throws!ConflictException(() { rules.update(manager, rule.id, j(`{"status":"draft"}`)); }));
    // threshold rules need a threshold and unknown event fields are rejected
    assert(throws!ValidationException(() { rules.create(engineer, j(`{"ruleCode":"R2","name":"x","ruleType":"threshold","threshold":0}`)); }));
    assert(throws!ValidationException(() { rules.create(engineer, j(`{"ruleCode":"R3","name":"x","matchField":"nope","matchValue":"1"}`)); }));
}

// Ingestion and correlation: threshold rules, threat intelligence, asset derivation, dry run, notifications
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto analyst = login(c, "analyst");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");

    auto web = c.useCase!Asset.create(analyst, j(`{"assetTag":"WEB-01","name":"Web","hostname":"web01","criticality":"critical"}`));
    auto rule = c.useCase!CorrelationRule.create(engineer, j(`{"ruleCode":"AUTH-001","name":"Brute force","ruleType":"threshold",
        "matchCategory":"authentication","matchField":"outcome","matchValue":"failure","groupBy":"sourceIp",
        "threshold":3,"windowSeconds":600,"severity":"high"}`));
    c.useCase!CorrelationRule.update(manager, rule.id, j(`{"status":"enabled"}`));
    c.useCase!ThreatIndicator.create(analyst, j(`{"value":"198.51.100.7","indicatorType":"ip","severity":"critical"}`));
    // a threat-intelligence rule controls indicator sightings
    auto ti = c.useCase!CorrelationRule.create(engineer, j(`{"ruleCode":"TI-001","name":"IOC","ruleType":"threatIntel"}`));
    c.useCase!CorrelationRule.update(manager, ti.id, j(`{"status":"enabled"}`));

    // two failures: below the threshold
    auto r1 = c.operations.ingest(analyst, bruteForce(c, 2, 0));
    assert(r1["accepted"].get!long == 2 && r1["rejected"].get!long == 0);
    assert(alertsOf(c, analyst).length == 0);
    // the third one fires; the asset is derived from the host name and raises the risk score
    c.operations.ingest(analyst, bruteForce(c, 1, 2));
    auto alerts = alertsOf(c, analyst);
    assert(alerts.length == 1);
    assert(alerts[0].correlationRuleId == rule.id && alerts[0].assetId == web.id && alerts[0].severity == Severity.high);
    assert(alerts[0].riskScore > 70);
    // further matches of the same group extend the alert instead of raising a new one
    c.operations.ingest(analyst, bruteForce(c, 2, 3));
    assert(alertsOf(c, analyst).length == 1);

    // a sighting of an active indicator raises a threat-intelligence alert
    c.operations.ingest(analyst, event(c, `{"message":"outbound","category":"network",
        "sourceIp":"10.0.0.5","destinationIp":"198.51.100.7"}`));
    assert(alertsOf(c, analyst).filter!(a => a.indicatorId.length > 0).array.length == 1);

    // invalid events are reported per index, valid ones accepted
    auto batch = Json.emptyArray;
    batch ~= j(`{"message":"no time"}`);
    batch ~= event(c, `{"message":"ok"}`);
    auto mixed = c.operations.ingest(analyst, batch);
    assert(mixed["accepted"].get!long == 1 && mixed["rejected"].get!long == 1);

    // dry run of the rule over the stored events
    auto test = c.operations.testRule(engineer, rule.id);
    assert(test["matched"].get!long == 5 && test["alerts"].get!long == 1);
    assert(throws!AccessDeniedException(() { c.operations.testRule(analyst, rule.id); }));

    // high-severity alerts notify the analysts (broadcast inbox)
    auto inbox = c.notifications.inbox(analyst, null);
    assert(inbox["unread"].get!long >= 1);
    auto first = inbox["items"][0]["id"].get!string;
    c.notifications.markRead(analyst, first);
    assert(c.notifications.unreadCount(analyst) == inbox["unread"].get!long - 1);
    c.notifications.dismissAll(analyst);
    assert(c.notifications.inbox(analyst, null)["items"].length == 0);
    // a broadcast dismissed by one user is still in the inbox of others
    assert(c.notifications.inbox(admin, null)["items"].length > 0);

    // overview and central search see the new objects
    auto o = c.overview.overview(analyst);
    assert(o["metrics"]["openAlerts"].get!long == 2);
    auto hits = c.search.search(analyst, "198.51.100.7");
    assert(hits["total"].get!long >= 1);
}

// Response: assignment, escalation into incidents, incident lifecycle, closing resolves alerts
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst");
    auto responder = login(c, "responder");
    auto engineer = login(c, "engineer");
    auto manager = login(c, "manager");

    auto rule = c.useCase!CorrelationRule.create(engineer, j(`{"ruleCode":"EXEC-1","name":"PsExec","matchField":"fileName",
        "matchValue":"psexesvc.exe","groupBy":"hostname","severity":"critical"}`));
    c.useCase!CorrelationRule.update(manager, rule.id, j(`{"status":"enabled"}`));
    c.operations.ingest(analyst, event(c, `{"message":"service installed","fileName":"psexesvc.exe","hostname":"dc01"}`));
    auto alert = alertsOf(c, analyst)[0];
    assert(alert.status == AlertStatus.open && alert.severity == Severity.critical);

    // assigning to oneself acknowledges; assignees must be users of the tenant
    auto assigned = c.operations.assign(analyst, alert.id, "");
    assert(assigned.assignedTo == "analyst" && assigned.status == AlertStatus.acknowledged);
    assert(throws!ValidationException(() { c.operations.assign(analyst, alert.id, "nobody"); }));

    // escalation needs the Respond scope and opens an incident with the alert's severity
    assert(throws!AccessDeniedException(() { c.operations.escalate(analyst, j(`{"alertIds":["` ~ alert.id ~ `"]}`)); }));
    auto incident = c.operations.escalate(responder, j(`{"alertIds":["` ~ alert.id ~ `"],"title":"Lateral movement","category":"unauthorizedAccess"}`));
    assert(incident.severity == Severity.critical && incident.alertCount == 1 && incident.slaDueAt.length > 0);
    assert(c.useCase!Alert.get(analyst, alert.id).status == AlertStatus.escalated);
    auto timeline = c.operations.incidentTimeline(analyst, incident.id);
    assert(timeline["entries"].length >= 2);

    // incidents are worked on by responders; closing is a SOC decision and needs lessons learned
    auto incidents = c.useCase!Incident;
    assert(throws!AccessDeniedException(() { incidents.update(analyst, incident.id, j(`{"status":"contained"}`)); }));
    incidents.update(responder, incident.id, j(`{"status":"contained","containmentActions":"Host isolated"}`));
    assert(throws!AccessDeniedException(() { incidents.update(responder, incident.id, j(`{"status":"closed","lessonsLearned":"x"}`)); }));
    assert(throws!ValidationException(() { incidents.update(manager, incident.id, j(`{"status":"closed"}`)); }));
    auto closed = incidents.update(manager, incident.id, j(`{"status":"closed","summary":"Contained lateral movement","lessonsLearned":"Restrict admin shares"}`));
    assert(closed.status == IncidentStatus.closed && closed.closedBy == "manager");
    // closing resolves the escalated alerts; closed incidents are sealed
    assert(c.useCase!Alert.get(analyst, alert.id).status == AlertStatus.resolved);
    assert(throws!ConflictException(() { incidents.update(manager, incident.id, j(`{"title":"changed"}`)); }));

    // events are evidence: only status and suppression reason change
    auto ev = c.useCase!SecurityEvent.list(analyst, ListQuery.init).items[0];
    assert(throws!ConflictException(() { c.useCase!SecurityEvent.update(analyst, ev.id, j(`{"message":"tampered"}`)); }));
    assert(throws!ValidationException(() { c.useCase!SecurityEvent.update(analyst, ev.id, j(`{"status":"suppressed"}`)); }));
    assert(c.useCase!SecurityEvent.update(analyst, ev.id, j(`{"status":"suppressed","suppressionReason":"Admin maintenance"}`)).status
        == EventStatus.suppressed);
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
    assert(throws!SiemException(() { c.authentication.login("", "viewer", demoPassword); }));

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
    auto hunter = roles.create(admin, j(`{"name":"ThreatHunter","description":"Hunts","scopes":["Edit","Engineer"]}`));
    assert(hunter.scopes.canFind("Display") && hunter.scopes.canFind("Engineer"));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"ThreatHunter","scopes":["Edit"]}`)); }));
    assert(throws!ValidationException(() { roles.create(admin, j(`{"name":"Operator","scopes":["TenantAdmin"]}`)); }));
    assert(throws!ValidationException(() { roles.update(admin, hunter.id, j(`{"name":"Renamed"}`)); }));

    auto user = c.iam.create(admin, j(`{"username":"hunter1","displayName":"Hunter","roles":["ThreatHunter"],"password":"HunterPass123"}`));
    auto hunterLogin = login(c, "hunter1", "HunterPass123");
    assert(hunterLogin.has(Scope.Engineer) && !hunterLogin.has(Scope.Respond));
    // roles still assigned cannot be deleted; built-in roles never
    assert(throws!ConflictException(() { roles.remove(admin, hunter.id); }));
    c.iam.update(admin, user.id, j(`{"roles":["Viewer"]}`));
    roles.remove(admin, hunter.id);
    assert(throws!SiemException(() { roles.remove(admin, "Viewer"); }));

    // the last administrator cannot lock themselves out; PlatformOperator is not grantable in IAM by tenants
    assert(throws!SiemException(() { c.iam.update(admin, admin.userId, j(`{"active":false}`)); }));
    // audit log records the changes
    assert(c.iam.auditTrail(admin, 100).length > 0);
}

// Multi-tenancy: isolation, onboarding with a first administrator, user limit, suspension, offboarding
unittest {
    auto c = testContainer();
    auto operator = login(c, "admin", "Bootstrap12345");
    auto analyst = login(c, "analyst");

    // only platform operators of the provider tenant manage tenants
    assert(throws!AccessDeniedException(() { c.tenants.list(analyst); }));
    auto created = c.tenants.create(operator, j(`{"id":"globex","name":"Globex SOC","maxUsers":2,
        "adminUsername":"admin","adminPassword":"Globex-Secure-26"}`));
    assert(created["id"].get!string == "globex");
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"Globex!","name":"x","adminPassword":"Globex-Secure-26"}`)); }));
    assert(throws!ValidationException(() { c.tenants.create(operator, j(`{"id":"globex","name":"x","adminPassword":"Globex-Secure-26"}`)); }));

    // the tenant administrator works in its own tenant only
    auto globex = login(c, "admin", "Globex-Secure-26", "globex");
    assert(globex.tenantId == "globex" && globex.has(Scope.Admin) && !globex.has(Scope.TenantAdmin));
    assert(throws!AccessDeniedException(() { c.tenants.list(globex); }));
    c.useCase!Asset.create(globex, j(`{"assetTag":"G-1","name":"Globex host"}`));
    c.useCase!Asset.create(analyst, j(`{"assetTag":"G-1","name":"Provider host"}`));   // same key, other tenant
    assert(c.useCase!Asset.list(globex, ListQuery.init).total == 1);
    assert(c.useCase!Asset.list(analyst, ListQuery.init).total == 1);
    auto providerAsset = c.useCase!Asset.list(analyst, ListQuery.init).items[0];
    assert(throws!NotFoundException(() { c.useCase!Asset.get(globex, providerAsset.id); }));
    assert(c.search.search(globex, "Provider host")["total"].get!long == 0);
    // users of one tenant are invisible to the other
    assert(c.iam.list(globex).length == 1);

    // user limit
    c.iam.create(globex, j(`{"username":"analyst","roles":["SecurityAnalyst"],"password":"GlobexUser123"}`));
    assert(throws!ConflictException(() { c.iam.create(globex, j(`{"username":"third","roles":["Viewer"],"password":"GlobexUser123"}`)); }));

    // suspension blocks sign-in; the provider tenant cannot be suspended; offboarding needs a suspended tenant
    assert(throws!ConflictException(() { c.tenants.remove(operator, "globex"); }));
    c.tenants.update(operator, "globex", j(`{"status":"suspended"}`));
    assert(throws!AuthenticationException(() { login(c, "admin", "Globex-Secure-26", "globex"); }));
    assert(throws!ConflictException(() { c.tenants.update(operator, defaultTenant, j(`{"status":"suspended"}`)); }));
    assert(c.tenants.remove(operator, "globex") > 0);
    assert(c.useCase!Asset.list(analyst, ListQuery.init).total == 1);
}

// File storage: authorizations per scope, validation, attachments, quota, integrity, audit, tenant isolation.
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst");
    auto viewer = login(c, "viewer");
    auto manager = login(c, "manager");
    auto responder = login(c, "responder");
    auto files = c.files;

    FileUpload up(string name, string content, string set = "", string id = "") {
        return FileUpload(name, "text/plain", cast(const(ubyte)[]) content, "", set, id);
    }

    // Edit uploads, Display only reads
    assert(throws!AccessDeniedException(() { files.upload(viewer, up("x.txt", "x")); }));
    auto f = files.upload(analyst, up("C:\\evidence\\auth.log", "Failed password for root"));
    assert(f.name == "auth.log" && f.size == 24 && f.createdBy == "analyst");
    assert(f.sha256 == "18de72db3efce304dea40af461b70ec0363a99d0fae71aa17a08f99f91f62489");
    StoredFile meta;
    assert(cast(string) files.download(viewer, f.id, meta) == "Failed password for root" && meta.id == f.id);
    assert(files.list(viewer).length == 1 && files.list(viewer, "", "", "AUTH").length == 1);
    assert(files.list(viewer, "", "", "nothing").length == 0);

    // validation: empty, nameless, attachment to a missing object or an unknown entity set
    assert(throws!ValidationException(() { files.upload(analyst, up("e.txt", "")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("..", "x")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("a.txt", "x", "assets", "missing")); }));
    assert(throws!ValidationException(() { files.upload(analyst, up("a.txt", "x", "users", "U1")); }));

    // attachments to a business object
    auto host = c.useCase!Asset.create(analyst, j(`{"assetTag":"FS-01","name":"File server"}`));
    auto att = files.upload(analyst, up("scan.txt", "clean", "assets", host.id));
    assert(files.list(viewer, "assets", host.id).length == 1 && files.list(viewer, "assets", "other").length == 0);

    // own files: Edit may change and delete them; files of others need Approve
    assert(throws!AccessDeniedException(() { files.remove(responder, att.id); }));
    assert(files.describe(analyst, att.id, "AV scan result").description == "AV scan result");
    assert(ManageFilesUseCase.mayChange(manager, att) && !ManageFilesUseCase.mayChange(responder, att));
    files.remove(manager, att.id);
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
