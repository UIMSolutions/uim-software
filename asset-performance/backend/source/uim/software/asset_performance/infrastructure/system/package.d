/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.system;

import std.datetime.systime : Clock, SysTime;
import std.datetime.timezone : UTC;
import core.time : msecs;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.infrastructure.security.random : randomHex;

@safe:

/// Wall clock in UTC.
class SystemClock : IClock {
    long nowUnix() { return Clock.currTime(UTC()).toUnixTime(); }

    string nowIso() {
        auto t = Clock.currTime(UTC());
        t.fracSecs = msecs(0);
        return t.toISOExtString(); // e.g. 2026-12-03T10:15:00Z
    }

    string today() { return Clock.currTime(UTC()).toISOExtString()[0 .. 10]; }
}

/// Generates ids like "eq-3f9a1c2b7d4e".
class RandomIdGenerator : IIdGenerator {
    string next(string prefix) { return prefix ~ "-" ~ randomHex(6); }
}
