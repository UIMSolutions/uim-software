/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.workers;

import std.algorithm.searching : startsWith;
import core.time : minutes;
import vibe.core.core : setTimer, Timer;
import vibe.core.log : logError;
import uim.platform.defense.ports.messaging;
import uim.platform.defense.ports.services : IRateLimiter, ITokenService;

@safe:

/// In-process event bus. Handlers subscribe to a topic prefix (e.g. "budget-triggers.").
/// A handler failure is logged and never breaks the business transaction that published the event.
class InProcessEventBus : IEventPublisher {
    private struct Subscription {
        string prefix;
        EventHandler handler;
    }

    private Subscription[] subscriptions;

    void subscribe(string prefix, EventHandler handler) {
        subscriptions ~= Subscription(prefix, handler);
    }

    void publish(DomainEvent event) {
        foreach (s; subscriptions) {
            if (!event.topic.startsWith(s.prefix)) continue;
            try s.handler(event);
            catch (Exception e) logError("event handler for %s failed: %s", event.topic, e.msg);
        }
    }
}

/// Periodic housekeeping (purges expired entries of the token revocation list and the rate limiters).
Timer startHousekeeping(ITokenService tokens, IRateLimiter[] limiters...) @trusted {
    auto owned = limiters.dup;
    return setTimer(10.minutes, () @safe nothrow {
        try {
            tokens.purgeRevoked();
            foreach (l; owned) l.purge();
        }
        catch (Exception) {}
    }, true);
}
