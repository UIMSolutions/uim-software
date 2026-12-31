/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.security.rate_limiter;

import uim.platform.eam.ports.services : IClock, IRateLimiter;

@safe:

/// Fixed-window rate limiter in memory (per instance). A limit of 0 switches it off.
class MemoryRateLimiter : IRateLimiter {
    private struct Window {
        long endsAt;
        long count;
    }

    /// Upper bound of tracked keys, so that many different addresses cannot exhaust the memory.
    enum size_t maxKeys = 50_000;

    private Window[string] windows;
    private long limit;
    private long windowSeconds;
    private IClock clock;

    this(long limit, long windowSeconds, IClock clock) {
        this.limit = limit;
        this.windowSeconds = windowSeconds > 0 ? windowSeconds : 1;
        this.clock = clock;
    }

    long acquire(string key) {
        if (limit <= 0) return 0;
        immutable now = clock.nowUnix();
        auto w = key in windows;
        if (w is null || w.endsAt <= now) {
            if (w is null && windows.length >= maxKeys) {
                purge();
                // Still full of live entries: fail closed for new keys instead of forgetting offenders.
                if (windows.length >= maxKeys) return windowSeconds;
            }
            windows[key] = Window(now + windowSeconds, 1);
            return 0;
        }
        if (w.count >= limit) return w.endsAt - now;
        w.count++;
        return 0;
    }

    void release(string key) {
        if (auto w = key in windows)
            if (w.count > 0) w.count--;
    }

    void purge() {
        immutable now = clock.nowUnix();
        string[] expired;
        foreach (key, ref w; windows)
            if (w.endsAt <= now) expired ~= key;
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
    auto limiter = new MemoryRateLimiter(2, 60, clock);
    assert(limiter.acquire("a") == 0 && limiter.acquire("a") == 0);
    assert(limiter.acquire("a") == 60);
    assert(limiter.acquire("b") == 0);          // keys are independent
    limiter.release("a");
    assert(limiter.acquire("a") == 0);          // a released attempt does not count
    clock.now += 60;
    assert(limiter.acquire("a") == 0);          // a new window
    clock.now += 60;
    limiter.purge();
    assert(limiter.windows.length == 0);
    auto off = new MemoryRateLimiter(0, 60, clock);
    foreach (_; 0 .. 100) assert(off.acquire("a") == 0);
}
