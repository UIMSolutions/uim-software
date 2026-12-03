/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.support;

import uim.software.asset_performance;

/// Deterministic clock for tests.
class FixedClock : IClock {
    long unix = 1_796_299_200; // 2026-12-03T00:00:00Z
    string day = "2026-12-03";
    long nowUnix() @safe { return unix; }
    string nowIso() @safe { return day ~ "T00:00:00Z"; }
    string today() @safe { return day; }
}

class SeqIds : IIdGenerator {
    int n;
    string next(string prefix) @safe { import std.conv : to; return prefix ~ "-" ~ (++n).to!string; }
}

Principal principal(string tenant, string[] roles...) @safe {
    return Principal("u-" ~ tenant, "tester." ~ tenant, "Tester", "", tenant, roles.dup, "en", "local");
}

Principal admin(string tenant = "t1") @safe { return principal(tenant, Role.display, Role.edit, Role.admin); }
Principal editor(string tenant = "t1") @safe { return principal(tenant, Role.edit); }
Principal viewer(string tenant = "t1") @safe { return principal(tenant, Role.display); }

AppConfig testConfig() @safe {
    AppConfig c;
    c.auth.jwtSecret = "unit-test-secret-unit-test-secret-0123";
    c.auth.pbkdf2Iterations = 1000;
    c.http.serveFrontend = false;
    return c;
}
