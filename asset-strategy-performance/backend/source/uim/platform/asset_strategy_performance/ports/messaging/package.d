/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.ports.messaging;

import vibe.data.json : Json;

@safe:

/// Domain event (e.g. "releases.updated"), published after a successful change.
struct DomainEvent {
    string topic;
    string tenantId;
    string entityId;
    string actor;
    string timestamp;
    Json payload;
    string previousStatus;   /// status before the change ("" for created / objects without status)
    Json previous;           /// object before the change (undefined for created objects)

    /// The current status of the payload.
    string status() const @trusted {
        auto s = "status" in payload;
        return s !is null && s.type == Json.Type.string ? s.get!string : "";
    }

    /// Text of a field after / before the change.
    string field(string name) const @trusted {
        return text(payload, name);
    }

    string previousField(string name) const @trusted {
        return text(previous, name);
    }

    /// True if the field changed (always true for created objects with a value).
    bool changed(string name) const {
        return field(name) != previousField(name);
    }

    private static string text(const Json j, string name) @trusted {
        if (j.type != Json.Type.object) return "";
        auto p = name in j;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }

    /// True if this event moved the object into the given status (not a re-save in that status).
    bool enteredStatus(string value) const {
        return status == value && previousStatus != value;
    }
}

/// Driven port: event publisher (in-process by default; a broker adapter can be plugged in).
interface IEventPublisher {
    void publish(DomainEvent event);
}

/// Driving port: subscriber callback.
alias EventHandler = void delegate(DomainEvent event) @safe;
