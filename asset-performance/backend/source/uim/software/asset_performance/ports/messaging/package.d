/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.ports.messaging;

@safe:

/// Business event emitted after a successful change.
struct DomainEvent {
    string type;       // e.g. "equipment.created"
    string tenant;
    string entityId;
    string actor;
    string timestamp;
}

/// Driven port for event brokers (log, Event Mesh, Kafka ...).
interface IEventPublisher {
    void publish(DomainEvent event);
}
