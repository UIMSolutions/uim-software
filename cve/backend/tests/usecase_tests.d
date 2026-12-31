module usecase_tests;

import uim.platform.cve;

@safe:

private class TestClock : IClock {
    long time = 1_800_000_000;
    long now() { return time; }
    string iso() { return "2027-01-15T08:00:00Z"; }
    string date(int plusDays = 0) {
        import core.time : days;
        import std.datetime.date : Date;
        return (Date(2027, 1, 15) + plusDays.days).toISOExtString;
    }
}

private struct Fixture {
    TestClock clock;
    Container c;
    string password;
    Principal admin;

    Principal signIn(string name, string pw) {
        return c.authentication.authenticate(c.authentication.login(name, pw).accessToken);
    }

    Principal user(Role role, string name) {
        User u;
        u.username = name;
        u.displayName = name;
        u.role = role;
        return signIn(name, c.users.create(admin, u).password);
    }
}

private Fixture setup() {
    Fixture f;
    f.clock = new TestClock;
    AppConfig config;
    config.storage.type = "memory";
    f.c = new Container(config, f.clock, new Pbkdf2PasswordHasher(1000));
    f.password = f.c.users.bootstrap("admin", "");
    assert(f.password.length == 20 && f.c.users.bootstrap("admin", "") == "");
    f.admin = f.signIn("admin", f.password);
    return f;
}

private void fails(ErrorKind kind, scope void delegate() @safe work, int line = __LINE__) {
    import std.conv : to;
    try work();
    catch (CveException e) {
        assert(e.kind == kind, "line " ~ line.to!string ~ ": " ~ e.messageKey);
        return;
    }
    assert(false, "no error in line " ~ line.to!string);
}

unittest {  // sign-in, lockout, password change
    auto f = setup();
    auto auth = f.c.authentication;
    assert(f.admin.mustChangePassword && f.admin.has(Scope.Admin));
    fails(ErrorKind.unauthenticated, { auth.login("nobody", "x"); });
    foreach (_; 0 .. 5) fails(ErrorKind.unauthenticated, { auth.login("admin", "wrong"); });
    fails(ErrorKind.unauthenticated, { auth.login("admin", f.password); });
    f.clock.time += 901;
    auto admin = f.signIn("ADMIN ", f.password);

    fails(ErrorKind.validation, { auth.changePassword(admin, "wrong", "a brand new password"); });
    fails(ErrorKind.validation, { auth.changePassword(admin, f.password, "short"); });
    auto old = auth.login("admin", f.password);
    auto next = auth.changePassword(admin, f.password, "a brand new password");
    fails(ErrorKind.unauthenticated, { auth.authenticate(old.accessToken); });
    assert(!auth.authenticate(next.accessToken).mustChangePassword);
}

unittest {  // refresh token rotation and reuse detection
    auto f = setup();
    auto auth = f.c.authentication;
    auto first = auth.login("admin", f.password);
    auto second = auth.refresh(first.refreshToken);
    assert(second.refreshToken.length && second.refreshToken != first.refreshToken);
    assert(auth.refresh(first.refreshToken).refreshToken == "");      // second tab, within the grace time
    f.clock.time += 60;
    fails(ErrorKind.unauthenticated, { auth.refresh(first.refreshToken); });    // stolen token
    fails(ErrorKind.unauthenticated, { auth.refresh(second.refreshToken); });   // ends the session
    fails(ErrorKind.unauthenticated, { auth.authenticate(second.accessToken); });
    foreach (bad; ["", ".", "x.y"]) fails(ErrorKind.unauthenticated, { auth.refresh(bad); });

    auto third = auth.login("admin", f.password);
    auth.logout(third.refreshToken);
    fails(ErrorKind.unauthenticated, { auth.authenticate(third.accessToken); });

    auto fourth = auth.login("admin", f.password);
    f.clock.time += 13 * 3600;
    fails(ErrorKind.unauthenticated, { auth.refresh(fourth.refreshToken); });
}

unittest {  // user administration
    auto f = setup();
    auto analyst = f.user(Role.Analyst, "ana");
    auto users = f.c.users;
    fails(ErrorKind.forbidden, { users.list(analyst, ""); });
    fails(ErrorKind.unauthenticated, { users.list(Principal.init, ""); });
    fails(ErrorKind.conflict, { f.user(Role.Viewer, "Ana"); });
    // the last administrator stays
    auto admin = users.list(f.admin, "admin")[0];
    fails(ErrorKind.conflict, { users.update(f.admin, admin.id, admin.version_, (ref u) { u.role = Role.Viewer; }); });
    fails(ErrorKind.conflict, { users.remove(f.admin, admin.id); });

    auto ana = users.list(f.admin, "ana")[0];
    auto token = f.c.authentication.login("ana", users.resetPassword(f.admin, ana.id).password).accessToken;
    ana = users.list(f.admin, "ana")[0];
    fails(ErrorKind.conflict, { users.update(f.admin, ana.id, ana.version_ - 1, (ref u) {}); });
    users.update(f.admin, ana.id, ana.version_, (ref u) { u.role = Role.Viewer; });
    assert(!f.c.authentication.authenticate(token).has(Scope.Edit));  // effective immediately
    ana = users.list(f.admin, "ana")[0];
    users.update(f.admin, ana.id, ana.version_, (ref u) { u.active = false; });
    fails(ErrorKind.unauthenticated, { f.c.authentication.authenticate(token); });
}

unittest {  // vulnerabilities, assets, findings
    auto f = setup();
    auto analyst = f.user(Role.Analyst, "ana");
    auto viewer = f.user(Role.Viewer, "vic");
    auto manager = f.user(Role.Manager, "max");
    auto records = f.c.records;

    Vulnerability v;
    v.cveId = "cve-2021-44228";
    v.title = "Log4Shell";
    v.cvssVector = "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H";
    fails(ErrorKind.forbidden, { records.create(viewer, v); });
    v = records.create(analyst, v);
    assert(v.cveId == "CVE-2021-44228" && v.cvssScore == 10 && v.severity == Severity.critical);
    fails(ErrorKind.conflict, { Vulnerability d = v; d.id = ""; records.create(analyst, d); });

    Asset a;
    a.name = "Shop";
    a = records.create(analyst, a);
    Finding x;
    x.vulnerabilityId = v.id;
    x.assetId = a.id;
    x = records.create(analyst, x);
    assert(x.dueOn == "2027-01-22");
    fails(ErrorKind.conflict, { records.remove!Asset(analyst, a.id); });
    assert(overview(records, viewer).openBySeverity[Severity.critical] == 1);

    // risk acceptance: managers only, and only with a reason
    alias Change = void delegate(ref Finding) @safe;
    Change accept = (ref f) { f.status = FindingStatus.accepted; f.comment = "isolated"; };
    fails(ErrorKind.forbidden, { records.update!Finding(analyst, x.id, 1, accept); });
    fails(ErrorKind.validation, { records.update!Finding(manager, x.id, 1, (ref f) { f.status = FindingStatus.accepted; }); });
    x = records.update!Finding(manager, x.id, 1, accept);
    fails(ErrorKind.conflict, { records.update!Finding(manager, x.id, 1, accept); });
    fails(ErrorKind.forbidden, { records.update!Finding(analyst, x.id, 2, (ref f) { f.status = FindingStatus.open; }); });
    fails(ErrorKind.forbidden, { records.remove!Finding(analyst, x.id); });
    assert(overview(records, viewer).openFindings == 0);
}
