/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.monitoring;

import std.datetime.stopwatch : StopWatch;
import std.datetime.systime : Clock;
import vibe.data.json : Json;

@safe:

/// Request metrics (counts per status class and route group, latency, uptime).
class RequestMetrics {
    private long started;
    private long total;
    private long[string] byClass;
    private long[string] byGroup;
    private long totalMicros;
    private long maxMicros;

    this() {
        started = Clock.currTime.toUnixTime;
    }

    void record(string path, int status, long micros) {
        total++;
        byClass[(status / 100).to!string ~ "xx"]++;
        // Unknown paths share one group, otherwise scanners could grow the table without limit.
        auto group = groupOf(path);
        byGroup[status == 404 && group !in byGroup ? "unknown" : group]++;
        totalMicros += micros;
        if (micros > maxMicros) maxMicros = micros;
    }

    Json snapshot(string storageKind, bool storageHealthy) {
        auto j = Json.emptyObject;
        j["uptimeSeconds"] = Clock.currTime.toUnixTime - started;
        j["requests"] = total;
        auto classes = Json.emptyObject;
        foreach (k, v; byClass) classes[k] = v;
        j["byStatusClass"] = classes;
        auto groups = Json.emptyObject;
        foreach (k, v; byGroup) groups[k] = v;
        j["byRoute"] = groups;
        j["avgLatencyMs"] = total ? cast(double) totalMicros / total / 1000.0 : 0.0;
        j["maxLatencyMs"] = cast(double) maxMicros / 1000.0;
        j["storage"] = storageKind;
        j["storageHealthy"] = storageHealthy;
        return j;
    }

    private static string groupOf(string path) {
        import std.array : split;
        auto parts = path.split("/");
        // /api/v1/<area>/<set>/...
        if (parts.length > 4 && parts[1] == "api") return parts[3] ~ "/" ~ parts[4];
        if (parts.length > 3 && parts[1] == "api") return parts[3];
        return "static";
    }
}

private import std.conv : to;
