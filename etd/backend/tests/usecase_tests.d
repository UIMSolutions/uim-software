/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case level tests against the memory store: authorization, tenant isolation, validation,
/// referential integrity, lifecycle rules, real-time correlation, incident closure gate, escalation,
/// threat intelligence sync, follow-up events, authentication lockout and IAM guards.
module usecase_tests;

import vibe.data.json : Json, parseJsonString;
import uim.platform.etd;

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

// CRUD, authorization, validation, references, tenant isolation, lifecycle
unittest {
    auto c = testContainer();
    auto admin = login(c, "admin", "Bootstrap12345");
    auto analyst = login(c, "analyst", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto sources = c.useCase!LogSource;

    // create + generated key + audit trail
    auto s = sources.create(analyst, j(`{"code":"S4P","name":"S/4HANA Production","owner":"Basis"}`));
    assert(s.id.length && s.id[0 .. 4] == "SRC-");
    assert(s.tenantId == defaultTenant && s.createdBy == "analyst");
    assert(s.status == LogSourceStatus.onboarding);

    // viewers can read but not write
    assert(sources.list(viewer, ListQuery.init).total == 1);
    assert(throws!AccessDeniedException(() { sources.create(viewer, j(`{"code":"X","name":"Y"}`)); }));

    // validation returns all field errors
    try {
        c.useCase!DetectionRule.create(analyst, j(`{"threshold":0,"windowMinutes":20000}`));
        assert(false);
    } catch (ValidationException e) {
        assert(e.fieldErrors.length == 4); // name, eventType, threshold, windowMinutes
    }
    assert(throws!ValidationException(() {
        c.useCase!ThreatIndicator.create(analyst, j(`{"indicatorType":"ip","value":"999.1.1.1"}`));
    }));

    // search, filter, paging
    sources.create(analyst, j(`{"code":"IAS","name":"Identity Service","owner":"IAM"}`));
    ListQuery q;
    q.search = "identity";
    assert(sources.list(analyst, q).total == 1);
    q = ListQuery.init;
    q.filters["owner"] = "Basis";
    assert(sources.list(analyst, q).items[0].code == "S4P");
    q = ListQuery.init;
    q.top = 1;
    auto page = sources.list(analyst, q);
    assert(page.items.length == 1 && page.total == 2);

    // references must exist in the same tenant
    auto events = c.useCase!SecurityEvent;
    assert(throws!ValidationException(() {
        events.create(analyst, j(`{"eventType":"logon.failed","logSourceId":"SRC-NOPE"}`));
    }));

    // rule lifecycle: activation needs the Approve scope; retired is final
    auto lead = login(c, "lead", "DemoUser12345");
    auto rules = c.useCase!DetectionRule;
    auto r = rules.create(analyst, j(`{"name":"Audit log off","eventType":"audit.config.*","severity":"critical"}`));
    assert(throws!AccessDeniedException(() { rules.update(analyst, r.id, j(`{"status":"active"}`)); }));
    assert(throws!AccessDeniedException(() { rules.create(analyst, j(`{"name":"x","eventType":"y","status":"active"}`)); }));
    assert(rules.update(lead, r.id, j(`{"status":"active"}`)).status == RuleStatus.active);
    rules.update(lead, r.id, j(`{"status":"disabled"}`));
    rules.update(lead, r.id, j(`{"status":"retired"}`));
    assert(throws!ConflictException(() { rules.update(lead, r.id, j(`{"status":"active"}`)); }));

    // system fields are never accepted from clients
    auto e = events.create(analyst, Json(["eventType": Json("logon.success"), "logSourceId": Json(s.id),
        "alertId": Json("ALR-FAKE")]));
    assert(e.alertId == "" && e.occurredAt.length);

    // tenant isolation
    Principal foreign = analyst;
    foreign.tenantId = "other";
    assert(sources.list(foreign, ListQuery.init).total == 0);
    assert(throws!NotFoundException(() { sources.get(foreign, s.id); }));

    // duplicate client keys are rejected
    sources.create(analyst, j(`{"id":"SRC-MIGRATED","code":"M","name":"Migrated"}`));
    assert(throws!ConflictException(() {
        sources.create(analyst, j(`{"id":"SRC-MIGRATED","code":"N","name":"Again"}`));
    }));

    // overview KPIs
    auto overview = c.overview.overview(viewer);
    assert(overview["tiles"][0]["entitySet"].get!string == "incidents");
    assert(overview["tiles"][5]["entitySet"].get!string == "log-sources");
    assert(overview["tiles"][5]["total"].get!long == 3);
    assert(admin.has(Scope.Admin));
}

// Real-time correlation: threshold rules, IOC matches, de-duplication, allow-list
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst", "DemoUser12345");
    auto lead = login(c, "lead", "DemoUser12345");

    auto src = c.useCase!LogSource.create(analyst, j(`{"code":"S4P","name":"S/4HANA Production"}`));
    auto rule = c.useCase!DetectionRule.create(lead, j(`{"name":"Brute force","eventType":"logon.*","severity":"high",
        "status":"active","threshold":3,"windowMinutes":10,"mitreTactic":"TA0006"}`));
    c.useCase!DetectionRule.create(analyst, j(`{"name":"Draft rule","eventType":"logon.failed","threshold":1}`));
    auto ioc = c.useCase!ThreatIndicator.create(analyst, j(`{"indicatorType":"ip","value":"198.51.100.22","severity":"critical"}`));
    c.useCase!ThreatIndicator.create(lead, j(`{"indicatorType":"ip","value":"10.20.0.15","status":"allowListed"}`));
    auto events = c.useCase!SecurityEvent;
    auto failed = Json(["eventType": Json("logon.failed"), "logSourceId": Json(src.id), "actorUser": Json("BATCH_FI"),
        "sourceIp": Json("10.20.0.15")]);

    // below the threshold nothing happens; the allow-listed IP suppresses the IOC check
    auto e1 = events.create(analyst, failed);
    events.create(analyst, failed);
    assert(events.get(analyst, e1.id).status == EventStatus.received);
    assert(c.useCase!Alert.list(analyst, ListQuery.init).total == 0);

    // the third event within the window raises one alert; the log source becomes active
    auto e3 = events.create(analyst, failed);
    auto correlated = events.get(analyst, e3.id);
    assert(correlated.status == EventStatus.correlated && correlated.matchedRuleId == rule.id);
    auto alerts = c.useCase!Alert.list(analyst, ListQuery.init);
    assert(alerts.total == 1 && alerts.items[0].ruleId == rule.id && alerts.items[0].severity == Severity.high);
    assert(c.useCase!LogSource.get(analyst, src.id).status == LogSourceStatus.active);
    assert(c.useCase!DetectionRule.get(analyst, rule.id).triggerCount == 1);

    // further events are added to the open alert (de-duplication)
    events.create(analyst, failed);
    alerts = c.useCase!Alert.list(analyst, ListQuery.init);
    assert(alerts.total == 1 && alerts.items[0].eventCount == 2);

    // a known malicious IP raises an IOC alert with the indicator severity
    auto hit = events.create(analyst, Json(["eventType": Json("http.request"), "logSourceId": Json(src.id),
        "sourceIp": Json("198.51.100.22")]));
    assert(events.get(analyst, hit.id).matchedIndicatorId == ioc.id);
    ListQuery q;
    q.filters["indicatorId"] = ioc.id;
    auto iocAlerts = c.useCase!Alert.list(analyst, q);
    assert(iocAlerts.total == 1 && iocAlerts.items[0].severity == Severity.critical);
    assert(c.useCase!ThreatIndicator.get(analyst, ioc.id).hitCount == 1);
}

// Escalation, incident lifecycle, closure gate, threat intelligence sync
unittest {
    auto c = testContainer();
    auto analyst = login(c, "analyst", "DemoUser12345");
    auto lead = login(c, "lead", "DemoUser12345");
    auto viewer = login(c, "viewer", "DemoUser12345");
    auto alerts = c.useCase!Alert;
    auto incidents = c.useCase!Incident;

    auto alert = alerts.create(analyst, j(`{"summary":"SAP_ALL assigned to JDOE","severity":"critical"}`));
    assert(alert.raisedAt.length);
    auto picked = alerts.update(analyst, alert.id, j(`{"status":"investigating"}`));
    assert(picked.acknowledgedBy == "analyst" && picked.assignedTo == "analyst");

    // an escalated alert must reference an incident
    assert(throws!ValidationException(() { alerts.update(analyst, alert.id, j(`{"status":"escalated"}`)); }));
    assert(throws!AccessDeniedException(() { c.response.escalate(viewer, alert.id, Json.emptyObject); }));

    // escalate: new incident (triaged), alert linked and resolved
    auto incident = c.response.escalate(analyst, alert.id, j(`{"category":"privilegeEscalation"}`));
    assert(incident.status == IncidentStatus.triaged && incident.severity == Severity.critical);
    assert(incident.category == IncidentCategory.privilegeEscalation && incident.detectedAt.length);
    auto linked = alerts.get(analyst, alert.id);
    assert(linked.status == AlertStatus.escalated && linked.incidentId == incident.id && linked.resolvedAt.length);
    assert(throws!ConflictException(() { c.response.escalate(analyst, alert.id, Json.emptyObject); }));

    // a second, still open alert on the same incident
    auto second = alerts.create(analyst, Json(["summary": Json("Follow-up logon"), "incidentId": Json(incident.id)]));

    // phases cannot be skipped backwards / closure requires the gate
    assert(throws!ConflictException(() { incidents.update(analyst, incident.id, j(`{"status":"closed"}`)); }));
    auto contained = incidents.update(analyst, incident.id, j(`{"status":"contained"}`));
    assert(contained.containedAt.length);
    incidents.update(analyst, incident.id, j(`{"status":"eradicated"}`));

    auto a = c.response.assessment(viewer, incident.id);
    assert(!a.ready && a.linkedAlerts == 2 && a.openAlerts == 1 && a.contained);
    assert(a.blockers == ["gate.rootCause", "gate.openAlerts"]);

    // critical incidents may only be closed by a lead, and only when the gate is passed
    try {
        incidents.update(lead, incident.id, j(`{"status":"closed"}`));
        assert(false);
    } catch (EtdException e) {
        assert(e.kind == ErrorKind.conflict && e.messageKey == "error.closureGate");
        assert(e.fieldErrors[0].field == "rootCause");
    }
    incidents.update(analyst, incident.id, j(`{"rootCause":"Emergency user without firefighter control"}`));
    alerts.update(analyst, second.id, j(`{"status":"closed"}`));
    assert(c.response.assessment(viewer, incident.id).ready);
    assert(throws!AccessDeniedException(() { incidents.update(analyst, incident.id, j(`{"status":"closed"}`)); }));
    auto closed = incidents.update(lead, incident.id, j(`{"status":"closed"}`));
    assert(closed.closedBy == "lead" && closed.closedAt.length);
    assert(throws!ConflictException(() { incidents.update(lead, incident.id, j(`{"status":"investigating"}`)); }));

    // the false-positive verdict needs the Approve scope
    auto fp = incidents.create(analyst, j(`{"title":"Scanner noise","severity":"low"}`));
    assert(throws!AccessDeniedException(() { incidents.update(analyst, fp.id, j(`{"status":"falsePositive"}`)); }));
    assert(incidents.update(lead, fp.id, j(`{"status":"falsePositive"}`)).closedBy == "lead");

    // threat intelligence sync of active indicators
    auto ioc = c.useCase!ThreatIndicator.create(analyst, j(`{"indicatorType":"domain","value":"evil.example"}`));
    auto synced = c.response.syncIndicator(analyst, ioc.id);
    assert(synced.externalRef.length && synced.externalRef[0 .. 3] == "TI-");
    c.useCase!ThreatIndicator.update(analyst, ioc.id, j(`{"status":"revoked"}`));
    assert(throws!ConflictException(() { c.response.syncIndicator(analyst, ioc.id); }));

    // overview reflects response metrics
    auto o = c.overview.overview(lead);
    assert(o["response"]["closedIncidents"].get!long == 1);
    assert(o["attention"]["openIncidents"].get!long == 0);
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
        c.iam.create(admin, j(`{"username":"analyst","password":"Another12345","roles":["Viewer"]}`));
    }));
    assert(throws!ValidationException(() {
        c.iam.create(admin, j(`{"username":"someone","password":"Another12345","roles":["Planner"]}`));
    }));
    assert(throws!ConflictException(() { c.iam.update(admin, admin.userId, j(`{"roles":["Viewer"]}`)); }));
    assert(throws!ConflictException(() { c.iam.remove(admin, admin.userId); }));
    auto ops = c.iam.create(admin, j(`{"username":"ops","password":"Operator12345","roles":["Analyst","SecurityLead"]}`));
    assert(c.iam.list(admin).length == 5);
    assert(throws!AccessDeniedException(() { c.iam.list(principal); }));

    // password change
    auto opsPrincipal = login(c, "ops", "Operator12345");
    assert(opsPrincipal.has(Scope.Approve) && !opsPrincipal.has(Scope.Admin));
    c.authentication.changePassword(opsPrincipal, "Operator12345", "NewSecret98765");
    assert(login(c, "ops", "NewSecret98765").username == "ops");
    assert(ops.roles == ["Analyst", "SecurityLead"]);
}

// Session security: current roles, ended sessions, forced password change, expired lock, profile checks
unittest {
    auto c = testContainer();
    auto auth = c.authentication;
    auto admin = login(c, "admin", "Bootstrap12345");
    User analyst;
    assert(c.users.tryFindByUsername("analyst", analyst));

    // a role change applies to tokens that were issued before
    auto token = auth.login("analyst", "DemoUser12345").token.token;
    assert(auth.authenticate(token).has(Scope.Edit));
    c.iam.update(admin, analyst.id, j(`{"roles":["Viewer"]}`));
    assert(!auth.authenticate(token).has(Scope.Edit));

    // an administrator can end all sessions; new sign-ins work
    c.iam.revokeSessions(admin, analyst.id);
    assert(throws!AuthenticationException(() { auth.authenticate(token); }));
    token = auth.login("analyst", "DemoUser12345").token.token;
    auto viewer = login(c, "viewer", "DemoUser12345");
    assert(throws!AccessDeniedException(() { c.iam.revokeSessions(viewer, analyst.id); }));

    // a reset password ends the sessions and has to be replaced by the user
    c.iam.update(admin, analyst.id, j(`{"password":"Temporary12345"}`));
    assert(throws!AuthenticationException(() { auth.authenticate(token); }));
    auto reset = auth.login("analyst", "Temporary12345");
    assert(reset.principal.mustChangePassword);
    auto second = auth.login("analyst", "Temporary12345").token.token;
    assert(throws!ValidationException(() { auth.changePassword(reset.principal, "Temporary12345", "Temporary12345"); }));
    auto changed = auth.changePassword(reset.principal, "Temporary12345", "MyOwnSecret777");
    assert(!auth.authenticate(changed.token.token).mustChangePassword);
    assert(throws!AuthenticationException(() { auth.authenticate(second); }));       // other devices
    assert(throws!AuthenticationException(() { auth.authenticate(reset.token.token); }));

    // an expired lock starts counting from zero again
    User locked;
    assert(c.users.tryFindByUsername("viewer", locked));
    locked.failedLogins = 5;
    locked.lockedUntil = "2020-01-01T00:00:00Z";
    c.users.save(locked);
    assert(!userView(locked, c.clock.nowIso())["locked"].get!bool);
    assert(throws!AuthenticationException(() { auth.login("viewer", "wrong-password"); }));
    assert(login(c, "viewer", "DemoUser12345").username == "viewer");

    // weaker password hashes are upgraded at sign-in
    locked.failedLogins = 0;
    locked.lockedUntil = "";
    locked.passwordHash = new Pbkdf2PasswordHasher(10).hash("DemoUser12345");
    c.users.save(locked);
    login(c, "viewer", "DemoUser12345");
    assert(c.users.tryFindByUsername("viewer", locked) && !c.hasher.needsRehash(locked.passwordHash));

    // languages and e-mail addresses are validated, language tags are normalized
    assert(throws!ValidationException(() { c.iam.update(admin, analyst.id, j(`{"language":"tlh"}`)); }));
    assert(throws!ValidationException(() { c.iam.update(admin, analyst.id, j(`{"email":"nobody"}`)); }));
    assert(c.iam.update(admin, analyst.id, j(`{"language":"nn-NO","email":"a@example.org"}`)).language == "nb");
    auth.setLanguage(viewer, "ja-JP");
    assert(c.users.tryFindByUsername("viewer", locked) && locked.language == "ja");
}

// Demo seed data loads and is consistent (all references resolve)
unittest {
    AppConfig config;
    config.auth.passwordIterations = 1000;
    config.auth.adminPassword = "Bootstrap12345";
    config.auth.jwtSecret = "0123456789abcdef0123456789abcdef";
    auto c = buildContainer(config, new MemoryDocumentStore);
    bootstrapIdentities(c);
    seedDemoData(c, "data/seed/demo.json");
    auto admin = login(c, "admin", "Bootstrap12345");
    assert(c.useCase!LogSource.list(admin, ListQuery.init).total == 4);

    static foreach (T; BusinessEntities) {{
        auto uc = c.useCase!T;
        foreach (item; uc.list(admin, ListQuery.init).items) {
            auto errors = validateEntity(item);
            assert(errors.length == 0, T.stringof ~ " " ~ item.id ~ " invalid");
            // re-saving every object passes the reference checks
            uc.update(admin, item.id, Json.emptyObject);
        }
    }}

    auto o = c.overview.overview(admin);
    assert(o["attention"]["criticalAlerts"].get!long == 2);
    assert(o["attention"]["silentSources"].get!long == 1);
    assert(o["attention"]["openIncidents"].get!long == 3);
    assert(o["incidents"].length == 3 && o["incidents"][0]["id"].get!string == "INC-0001");
    assert(o["mitreCoverage"]["TA0006 Credential Access"].get!long == 1);
    assert(!c.response.assessment(admin, "INC-0001").ready);
    assert(c.response.assessment(admin, "INC-0002").ready);
}
