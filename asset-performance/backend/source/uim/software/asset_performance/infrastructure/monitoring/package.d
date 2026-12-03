/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.monitoring;

import std.datetime.systime : Clock;
import std.datetime.timezone : UTC;
import vibe.data.json;
import uim.software.asset_performance.ports.messaging : DomainEvent;

@safe:

/// In-process request metrics and a bounded log of recent business events.
class Metrics {
    enum maxEvents = 100;

    long requests;
    long clientErrors;
    long serverErrors;
    long totalMicros;
    long startedAt;
    private DomainEvent[] events;

    this() { startedAt = Clock.currTime(UTC()).toUnixTime(); }

    void recordRequest(int status, long micros) nothrow @nogc {
        requests++;
        totalMicros += micros;
        if (status >= 500) serverErrors++;
        else if (status >= 400) clientErrors++;
    }

    void recordEvent(DomainEvent e) {
        events ~= e;
        if (events.length > maxEvents) events = events[$ - maxEvents .. $];
    }

    const(DomainEvent)[] recentEvents(string tenant) const {
        const(DomainEvent)[] r;
        foreach_reverse (ref e; events) if (e.tenant == tenant) r ~= e;
        return r;
    }

    Json toJson() const {
        auto j = Json.emptyObject;
        j["requests"] = requests;
        j["clientErrors"] = clientErrors;
        j["serverErrors"] = serverErrors;
        j["avgLatencyMs"] = requests ? (cast(double) totalMicros / requests) / 1000.0 : 0.0;
        j["uptimeSeconds"] = Clock.currTime(UTC()).toUnixTime() - startedAt;
        return j;
    }
}
