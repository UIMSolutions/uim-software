module uim.platform.cve.presentation.http.rate_limiter;

@safe:

/// Fixed one-minute window per key (client address).
class RateLimiter {
    private long limit;
    private long window;
    private long[string] hits;

    this(long perMinute) {
        limit = perMinute;
    }

    /// Counts a request; false when the key exceeded its limit in the current minute.
    bool allow(string key, long now) {
        if (now / 60 != window) {
            window = now / 60;
            hits = null;            // also bounds the memory
        }
        return ++hits.require(key, 0) <= limit;
    }
}

unittest {
    auto r = new RateLimiter(2);
    assert(r.allow("a", 60) && r.allow("a", 61) && !r.allow("a", 62));
    assert(r.allow("b", 62) && r.allow("a", 120));
}
