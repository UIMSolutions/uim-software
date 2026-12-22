/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.workers;

import std.algorithm.searching : startsWith;
import core.time : Duration, minutes;
import vibe.core.core : setTimer, Timer;
import vibe.core.log : logError;
import uim.platform.asset_strategy_performance.ports.messaging;
import uim.platform.asset_strategy_performance.ports.services : ITokenService;

@safe:

/// In-process event bus. Handlers subscribe to a topic prefix (e.g. "change-requests.").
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

/// Periodic housekeeping: purges expired entries of the token revocation list every 10 minutes and runs the
/// business jobs (overdue documents, event retention, notification cleanup) every `interval`.
Timer[] startHousekeeping(ITokenService tokens, void delegate() @safe jobs = null, Duration interval = 5.minutes) @trusted {
    Timer[] timers;
    timers ~= setTimer(10.minutes, () @safe nothrow {
        try tokens.purgeRevoked();
        catch (Exception) {}
    }, true);
    if (jobs !is null)
        timers ~= setTimer(interval, () @safe nothrow {
            try jobs();
            catch (Exception e) {
                try logError("housekeeping failed: %s", e.msg);
                catch (Exception) {}
            }
        }, true);
    return timers;
}
