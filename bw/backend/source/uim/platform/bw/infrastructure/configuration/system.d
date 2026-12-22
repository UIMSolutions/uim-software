/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.infrastructure.configuration.system;

import std.conv : to;
import std.datetime.systime : Clock, SysTime;
import std.datetime.timezone : UTC;
import std.string : toUpper, replace;
import uim.platform.bw.infrastructure.security.random : randomHex;
import uim.platform.bw.ports.services;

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

/// Readable, collision-resistant business keys, e.g. "ALR-7F3A9C21".
class PrefixedIdGenerator : IIdGenerator {
    string next(string entitySet) {
        return prefixOf(entitySet) ~ "-" ~ randomHex(6).toUpper;
    }

    static string prefixOf(string entitySet) pure {
        switch (entitySet) {
        case "info-areas": return "IA";
        case "info-objects": return "IO";
        case "hierarchies": return "HIE";
        case "adsos": return "ADSO";
        case "composite-providers": return "CP";
        case "open-hub-destinations": return "OHD";
        case "data-sources": return "DS";
        case "transformations": return "TRF";
        case "data-transfer-processes": return "DTP";
        case "process-chains": return "PC";
        case "data-flows": return "DF";
        case "run-logs": return "RUN";
        case "queries": return "QRY";
        case "planning-objects": return "PLN";
        case "api-definitions": return "API";
        case "analysis-authorizations": return "AA";
        case "notifications": return "NTF";
        case "roles": return "ROL";
        case "users": return "USR";
        default: return entitySet.length >= 3 ? entitySet[0 .. 3].toUpper : "OBJ";
        }
    }
}

unittest {
    auto clock = new SystemClock;
    assert(clock.iso(0) == "1970-01-01T00:00:00Z");
    auto id = new PrefixedIdGenerator().next("queries");
    assert(id.length == 16 && id[0 .. 4] == "QRY-");
}
