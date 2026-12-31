/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.security.rate_limiter;

import uim.platform.etd.ports.services : IClock, IRateLimiter;

@safe:

/// Fixed one-minute window counter per key, kept in memory (per process).
class MemoryRateLimiter : IRateLimiter {
    private struct Window {
        long start;
        size_t used;
    }

    enum long windowSeconds = 60;
    private Window[string] windows;
    private size_t maxKeys;
    private IClock clock;

    this(IClock clock, size_t maxKeys = 50_000) {
        this.clock = clock;
        this.maxKeys = maxKeys;
    }

    bool tryAcquire(string key, size_t limit, out long retryAfterSeconds) {
        if (limit == 0) return true;
        immutable now = clock.nowUnix();
        if (key !in windows && windows.length >= maxKeys) {
            purge();
            // Still full: unknown callers share one window, so memory stays bounded.
            if (windows.length >= maxKeys) key = "overflow";
        }
        auto w = windows.get(key, Window(now, 0));
        if (now - w.start >= windowSeconds) w = Window(now, 0);
        if (w.used >= limit) {
            retryAfterSeconds = windowSeconds - (now - w.start);
            return false;
        }
        w.used++;
        windows[key] = w;
        return true;
    }

    void purge() {
        immutable now = clock.nowUnix();
        string[] expired;
        foreach (key, w; windows) if (now - w.start >= windowSeconds) expired ~= key;
        foreach (key; expired) windows.remove(key);
    }
}

unittest {
    static class FakeClock : IClock {
        long now = 1000;
        string nowIso() { return ""; }
        long nowUnix() { return now; }
        string iso(long) { return ""; }
    }

    auto clock = new FakeClock;
    auto limiter = new MemoryRateLimiter(clock, 2);
    long retry;
    assert(limiter.tryAcquire("a", 2, retry) && limiter.tryAcquire("a", 2, retry));
    clock.now += 20;
    assert(!limiter.tryAcquire("a", 2, retry) && retry == 40);
    assert(limiter.tryAcquire("b", 2, retry));          // independent keys
    assert(limiter.tryAcquire("c", 1, retry));          // table full: shared window
    assert(!limiter.tryAcquire("d", 1, retry));
    clock.now += 40;
    assert(limiter.tryAcquire("a", 2, retry));          // new window
    assert(limiter.tryAcquire("a", 0, retry));          // 0 = unlimited
}
