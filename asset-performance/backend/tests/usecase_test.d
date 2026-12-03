/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.usecase_test;

import std.algorithm.searching : canFind;
import std.exception : assertThrown, collectException;
import uim.software.asset_performance;
import tests.support;

private Container newContainer() @safe {
    return new Container(testConfig(), new MemoryDocumentStorage());
}

@safe unittest { // CRUD, audit fields, derived values, tenant isolation
    auto c = newContainer();
    auto uc = c.failureModes;

    FailureMode fm;
    fm.name = "Seal leak"; fm.modelId = "mdl-1"; fm.severity = FailureSeverity.major;
    fm.occurrenceProbability = 5; fm.detectability = 5;
    auto created = uc.create(editor("t1"), fm);
    assert(created.id.length && created.tenantId == "t1" && created.createdBy == "tester.t1");
    assert(created.riskPriorityNumber == 200 && created.riskClass == RiskClass.high);

    assertThrown!NotFoundException(uc.get(editor("t2"), created.id)); // other tenant
    assert(uc.query(viewer("t2"), QueryOptions.init).total == 0);

    created.detectability = 1;
    auto updated = uc.update(editor("t1"), created);
    assert(updated.riskPriorityNumber == 40 && updated.riskClass == RiskClass.low);

    fm.id = created.id;
    assertThrown!ConflictException(uc.create(editor("t1"), fm));
    uc.remove(editor("t1"), created.id);
    assertThrown!NotFoundException(uc.remove(editor("t1"), created.id));
}

@safe unittest { // authorization in use cases
    auto c = newContainer();
    Equipment e; e.name = "Pump"; e.serialNumber = "SN";
    assertThrown!AuthorizationException(c.equipment.create(viewer, e));
    assertThrown!AuthenticationException(c.equipment.query(Principal.init, QueryOptions.init));
    auto v = collectException!ValidationException(c.equipment.create(editor, Equipment.init));
    assert(v !is null && v.details.canFind("name:required"));
}

@safe unittest { // query: search, filter, sort, paging
    auto c = newContainer();
    foreach (i, n; ["Charlie pump", "alpha pump", "Bravo compressor"]) {
        Equipment e; e.name = n; e.serialNumber = "S"; e.criticality = i == 2 ? Criticality.high : Criticality.low;
        c.equipment.create(editor, e);
    }
    QueryOptions o;
    o.search = "PUMP";
    assert(c.equipment.query(viewer, o).total == 2);
    o = QueryOptions.init;
    o.filters = ["criticality": "high"];
    assert(c.equipment.query(viewer, o).items[0].name == "Bravo compressor");
    o = QueryOptions.init;
    o.orderBy = "name"; o.descending = true; o.top = 1; o.skip = 1;
    auto page = c.equipment.query(viewer, o);
    assert(page.total == 3 && page.items.length == 1 && page.items[0].name == "Bravo compressor");
}

@safe unittest { // login, lockout, disabled account, change password
    auto c = newContainer();
    assert(c.bootstrapAdmin().length > 0, "generated password returned");
    auto clock = new FixedClock;
    auto auth = new AuthenticateUseCase(c.userRepo, c.hasher, c.tokens, clock);
    auto users = c.users;
    UserDto d; d.username = "Max"; d.roles = [cast(string) Role.edit];
    auto max = users.create(admin("default"), d, "Passw0rd!");
    assert(max.username == "max");

    auto r = auth.login(LoginRequest("MAX", "Passw0rd!"));
    assert(r.token.length && r.principal.hasRole(Role.edit) && r.user.lastLoginAt.length);

    foreach (_; 0 .. 5) assertThrown!AuthenticationException(auth.login(LoginRequest("max", "wrong")));
    auto locked = collectException!AuthenticationException(auth.login(LoginRequest("max", "Passw0rd!")));
    assert(locked !is null && locked.code == "accountLocked");
    clock.unix += 301;
    auth.login(LoginRequest("max", "Passw0rd!"));

    auth.changePassword(r.principal, "Passw0rd!", "N3wPassword");
    assertThrown!AuthenticationException(auth.login(LoginRequest("max", "Passw0rd!")));
    auth.login(LoginRequest("max", "N3wPassword"));

    max.active = false;
    users.update(admin("default"), max);
    auto disabled = collectException!AuthenticationException(auth.login(LoginRequest("max", "N3wPassword")));
    assert(disabled !is null && disabled.code == "accountDisabled");
    assertThrown!AuthenticationException(auth.principalOf(r.principal), "disabled user's token is rejected");
}

@safe unittest { // IAM safeguards
    auto c = newContainer();
    c.bootstrapAdmin();
    User a;
    assert(c.userRepo.tryFindByUsername("admin", a));
    auto me = AuthenticateUseCase.toPrincipal(a);

    assertThrown!AuthorizationException(c.users.list(editor("default")));
    auto self = UserDto.from(a);
    self.roles = [cast(string) Role.edit];
    assertThrown!ValidationException(c.users.update(me, self));
    assertThrown!ValidationException(c.users.remove(me, a.id));

    UserDto d; d.username = "admin"; // duplicate
    assertThrown!ConflictException(c.users.create(me, d, "Passw0rd!"));
    assert(c.users.list(me).length == 1);
    assert(c.users.list(admin("other-tenant")).length == 0, "tenant scoped");
}

@safe unittest { // demo seed is idempotent and overview aggregates
    auto c = newContainer();
    auto first = c.seeder.seed(c.systemPrincipal);
    auto second = c.seeder.seed(c.systemPrincipal);
    assert(first.inserted > 20 && second.inserted == 0 && second.skipped == first.inserted);
    auto o = c.overview.overview(viewer(c.config.auth.defaultTenant));
    assert(o.counts["equipment"] == 3 && o.overdueMaintenance.length == 1);
    assert(o.criticalIndicators[0].status == IndicatorStatus.critical);
    assert(o.topRisks[0].id == "fm-bearing-wear");
}
