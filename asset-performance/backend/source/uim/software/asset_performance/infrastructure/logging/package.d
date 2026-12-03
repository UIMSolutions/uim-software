/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.logging;

import vibe.core.log;
import uim.software.asset_performance.ports.messaging;
import uim.software.asset_performance.infrastructure.monitoring;

@safe:

/// Publishes domain events to the application log and the metrics event buffer.
/// Replace with an Event Mesh / Kafka adapter by implementing IEventPublisher.
class LogEventPublisher : IEventPublisher {
    private Metrics metrics;

    this(Metrics metrics) { this.metrics = metrics; }

    void publish(DomainEvent e) {
        logInfo("event type=%s tenant=%s id=%s actor=%s", e.type, e.tenant, e.entityId, e.actor);
        if (metrics !is null) metrics.recordEvent(e);
    }
}

/// Maps config log levels to vibe.d.
void configureLogging(string level) @trusted {
    LogLevel l;
    switch (level) {
        case "trace": l = LogLevel.trace; break;
        case "debug": l = LogLevel.debug_; break;
        case "warn", "warning": l = LogLevel.warn; break;
        case "error": l = LogLevel.error; break;
        default: l = LogLevel.info;
    }
    setLogLevel(l);
}
