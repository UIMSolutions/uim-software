/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.ports.services;

import uim.platform.eam.domain;

@safe:

/// Issued access token.
struct IssuedToken {
    string token;
    string tokenId;
    long expiresAt;   /// unix seconds
    long expiresIn;   /// seconds
}

/// Driven port: JWT issuing and verification.
interface ITokenService {
    /// Mode of the token service ("local" = HS256 issued here, "xsuaa" = RS256 issued by XSUAA).
    string mode() const;
    bool canIssue() const;
    IssuedToken issue(const ref Principal principal);
    /// Verifies a compact JWT. Throws AuthenticationException when invalid.
    Principal verify(string token);
    void revoke(string tokenId, long expiresAt);
    void purgeRevoked();
}

/// Driven port: one-way password hashing.
interface IPasswordHasher {
    string hash(string password);
    bool verify(string password, string encoded);
    /// True if the hash was made with weaker parameters than the current ones (it is replaced at the next sign-in).
    bool needsRehash(string encoded);
}

/// Security relevant event (login, logout, user change, access denied).
struct AuditEvent {
    string timestamp;
    string tenantId;
    string actor;
    string action;
    string target;
    bool success;
    string detail;
}

/// Driven port: security audit log.
interface IAuditLog {
    void record(AuditEvent event);
    /// Latest events of a tenant. Events without a tenant (e.g. sign-in attempts of unknown users) can carry data
    /// of any tenant and are included only on request.
    AuditEvent[] recent(string tenantId, size_t max = 200, bool withUnassigned = false);
}

/// Driven port: limits how often something may happen per key (client address, user).
interface IRateLimiter {
    /// Counts one attempt. Returns 0 if it is allowed, otherwise the seconds to wait.
    long acquire(string key);
    /// Takes back one counted attempt (e.g. a successful sign-in).
    void release(string key);
    /// Forgets expired entries.
    void purge();
}

/// Driven port: clock (testable time).
interface IClock {
    /// ISO-8601 UTC timestamp.
    string nowIso();
    /// Unix seconds.
    long nowUnix();
    /// ISO-8601 UTC timestamp of a unix time.
    string iso(long unixSeconds);
}

/// Driven port: identifier generator.
interface IIdGenerator {
    string next(string prefix);
}
