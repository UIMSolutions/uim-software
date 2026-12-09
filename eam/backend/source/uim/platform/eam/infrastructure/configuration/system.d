/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.configuration.system;

import std.conv : to;
import std.datetime.systime : Clock, SysTime;
import std.datetime.timezone : UTC;
import std.string : toUpper, replace;
import uim.platform.eam.infrastructure.security.random : randomHex;
import uim.platform.eam.ports.services;

@safe:

/// Wall clock in UTC.
class SystemClock : IClock {
    string nowIso() {
        return iso(nowUnix());
    }

    long nowUnix() {
        return Clock.currTime(UTC()).toUnixTime;
    }

    string iso(long unixSeconds) {
        return SysTime.fromUnixTime(unixSeconds, UTC()).toISOExtString();
    }
}

/// Readable, collision-resistant business keys, e.g. "MO-7F3A9C21".
class PrefixedIdGenerator : IIdGenerator {
    string next(string entitySet) {
        return prefixOf(entitySet) ~ "-" ~ randomHex(4).toUpper;
    }

    static string prefixOf(string entitySet) pure {
        switch (entitySet) {
        case "functional-locations": return "FL";
        case "equipment": return "EQ";
        case "work-centers": return "WC";
        case "material-boms": return "BOM";
        case "maintenance-notifications": return "MN";
        case "maintenance-orders": return "MO";
        case "maintenance-plans": return "MP";
        case "maintenance-items": return "MI";
        case "users": return "USR";
        default: return entitySet.length >= 3 ? entitySet[0 .. 3].toUpper : "OBJ";
        }
    }
}

unittest {
    auto clock = new SystemClock;
    assert(clock.iso(0) == "1970-01-01T00:00:00Z");
    auto id = new PrefixedIdGenerator().next("maintenance-orders");
    assert(id.length == 11 && id[0 .. 3] == "MO-");
}
