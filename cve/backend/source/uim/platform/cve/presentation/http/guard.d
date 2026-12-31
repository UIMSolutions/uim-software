/// What the JSON API and the web pages have in common: limits, client address, status codes and headers.
module uim.platform.cve.presentation.http.guard;

import std.algorithm.searching : startsWith;
import std.array : split;
import std.string : strip;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.cve.domain;
import uim.platform.cve.presentation.http.rate_limiter;
import uim.platform.cve.presentation.http.services;

@safe:

class Guard {
    private Services s;
    private RateLimiter requests, logins;

    this(Services s) {
        this.s = s;
        requests = new RateLimiter(s.config.limits.requestsPerMinute);
        logins = new RateLimiter(s.config.limits.loginsPerMinute);
    }

    /// Counts the request of this client; throws when there are too many.
    void admit(HTTPServerRequest req, bool isLogin) {
        auto client = clientAddress(req);
        if (!requests.allow(client, s.clock.now) || (isLogin && !logins.allow(client, s.clock.now)))
            throw tooManyRequests();
    }

    bool isHttps(HTTPServerRequest req) {
        return req.tls || s.config.server.secureCookies
            || (s.config.server.trustProxy && req.headers.get("X-Forwarded-Proto", "") == "https");
    }

    /// The last X-Forwarded-For entry is the one our own proxy added; earlier ones can be forged.
    private string clientAddress(HTTPServerRequest req) {
        if (s.config.server.trustProxy) {
            auto forwarded = req.headers.get("X-Forwarded-For", "").split(",");
            if (forwarded.length) return forwarded[$ - 1].strip;
        }
        return req.clientAddress.toAddressString;
    }
}

int statusOf(ErrorKind kind) {
    final switch (kind) {
    case ErrorKind.validation: return 400;
    case ErrorKind.unauthenticated: return 401;
    case ErrorKind.forbidden: return 403;
    case ErrorKind.notFound: return 404;
    case ErrorKind.conflict: return 409;
    case ErrorKind.tooManyRequests: return 429;
    case ErrorKind.unavailable: return 503;
    }
}

/// Headers of every response, API, pages and static files.
void securityHeaders(HTTPServerResponse res, bool https) {
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["X-Frame-Options"] = "DENY";
    res.headers["Referrer-Policy"] = "no-referrer";
    res.headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
    res.headers["Cross-Origin-Opener-Policy"] = "same-origin";
    if (https) res.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains";
}
