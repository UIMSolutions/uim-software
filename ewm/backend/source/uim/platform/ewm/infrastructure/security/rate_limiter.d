/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.security.rate_limiter;

import uim.platform.ewm.ports.services : IClock, IRateLimiter;

@safe:

/// Fixed-window request counter per key (client address or user). Memory is bounded: expired windows are
/// purged by the housekeeping worker and whenever the table reaches its maximum size.
/// Counters are per process; put a shared limit into the ingress when running several instances.
class WindowRateLimiter : IRateLimiter {
    private struct Window {
        long start;
        long count;
    }

    private Window[string] windows;
    private IClock clock;
    private long limit;
    private long windowSeconds;
    private enum maxKeys = 50_000;

    /// `limit` hits per window; 0 switches the limiter off.
    this(IClock clock, long limit, long windowSeconds = 60) {
        this.clock = clock;
        this.limit = limit;
        this.windowSeconds = windowSeconds;
    }

    long retryAfter(string key) {
        if (limit <= 0) return 0;
        immutable now = clock.nowUnix();
        auto w = key in windows;
        if (w is null || now >= w.start + windowSeconds || w.count < limit) return 0;
        return w.start + windowSeconds - now;
    }

    void hit(string key) {
        if (limit <= 0) return;
        immutable now = clock.nowUnix();
        if (auto w = key in windows) {
            if (now < w.start + windowSeconds) {
                w.count++;
                return;
            }
        } else if (windows.length >= maxKeys) {
            purge();
            if (windows.length >= maxKeys) windows = null;   // address flood: start over rather than grow
        }
        windows[key] = Window(now, 1);
    }

    void purge() {
        immutable now = clock.nowUnix();
        string[] expired;
        foreach (key, ref w; windows)
            if (now >= w.start + windowSeconds) expired ~= key;
        foreach (key; expired) windows.remove(key);
    }
}

unittest {
    static class TestClock : IClock {
        long now = 1000;
        string nowIso() { return ""; }
        long nowUnix() { return now; }
        string iso(long) { return ""; }
    }

    auto clock = new TestClock;
    auto limiter = new WindowRateLimiter(clock, 2, 60);
    limiter.hit("a");
    assert(limiter.retryAfter("a") == 0);
    limiter.hit("a");
    assert(limiter.retryAfter("a") == 60 && limiter.retryAfter("b") == 0);
    clock.now += 60;
    assert(limiter.retryAfter("a") == 0);
    limiter.purge();
    assert(limiter.windows.length == 0);
    auto off = new WindowRateLimiter(clock, 0);
    off.hit("a");
    assert(off.retryAfter("a") == 0);
}
