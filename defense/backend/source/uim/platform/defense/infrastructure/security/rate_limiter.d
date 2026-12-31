/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.security.rate_limiter;

import uim.platform.defense.ports.services : IClock, IRateLimiter;

@safe:

/// Fixed-window request counter per key (client address or user), kept in memory.
/// With several instances each one counts on its own, so the effective limit is limit × instances.
class MemoryRateLimiter : IRateLimiter {
    private struct Window {
        long started;
        long count;
    }

    /// Above this number of keys expired windows are dropped immediately instead of by the housekeeping.
    private enum size_t maxKeys = 10_000;

    private IClock clock;
    private long limit;
    private long windowSeconds;
    private Window[string] windows;

    /// limit <= 0 switches the limiter off.
    this(IClock clock, long limit, long windowSeconds = 60) {
        this.clock = clock;
        this.limit = limit;
        this.windowSeconds = windowSeconds;
    }

    long hit(string key) {
        if (limit <= 0) return 0;
        immutable now = clock.nowUnix();
        auto w = key in windows;
        if (w is null || now - w.started >= windowSeconds) {
            if (w is null && windows.length >= maxKeys) purge();
            windows[key] = Window(now, 1);
            return 0;
        }
        w.count++;
        if (w.count <= limit) return 0;
        immutable wait = w.started + windowSeconds - now;
        return wait > 0 ? wait : 1;
    }

    void purge() {
        immutable now = clock.nowUnix();
        string[] expired;
        foreach (key, w; windows)
            if (now - w.started >= windowSeconds) expired ~= key;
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
    auto limiter = new MemoryRateLimiter(clock, 2, 60);
    assert(limiter.hit("a") == 0 && limiter.hit("a") == 0);
    clock.now += 10;
    assert(limiter.hit("a") == 50);
    assert(limiter.hit("b") == 0);
    clock.now += 50;
    assert(limiter.hit("a") == 0);
    clock.now += 60;
    limiter.purge();
    assert(limiter.windows.length == 0);
    assert(new MemoryRateLimiter(clock, 0).hit("a") == 0);
}
