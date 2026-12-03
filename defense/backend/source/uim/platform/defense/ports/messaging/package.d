module uim.platform.defense.ports.messaging;

import vibe.data.json : Json;

@safe:

/// Domain event (e.g. "missions.created"), published after a successful change.
struct DomainEvent {
    string topic;
    string tenantId;
    string entityId;
    string actor;
    string timestamp;
    Json payload;
}

/// Driven port: event publisher (in-process by default; a broker adapter can be plugged in).
interface IEventPublisher {
    void publish(DomainEvent event);
}

/// Driving port: subscriber callback.
alias EventHandler = void delegate(DomainEvent event) @safe;
