/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.workers;

import std.algorithm.searching : startsWith;
import core.time : minutes;
import vibe.core.core : setTimer, Timer;
import vibe.core.log : logError;
import uim.platform.ewm.ports.messaging;
import uim.platform.ewm.ports.services : IRateLimiter, ITokenService;

@safe:

/// In-process event bus. Handlers subscribe to a topic prefix (e.g. "deployments.").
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

/// Periodic housekeeping: purges the token revocation list and the rate limit windows.
Timer startHousekeeping(ITokenService tokens, IRateLimiter[] limiters...) @trusted {
    auto windows = limiters.dup;
    return setTimer(10.minutes, () @safe nothrow {
        try {
            tokens.purgeRevoked();
            foreach (l; windows) l.purge();
        } catch (Exception e) logError("housekeeping failed: %s", e.msg);
    }, true);
}
