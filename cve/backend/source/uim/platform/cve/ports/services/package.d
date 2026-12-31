module uim.platform.cve.ports.services;

import uim.platform.cve.domain.entities : AuditEntry, Principal;

@safe:

interface IClock {
    long now();                    /// unix time
    string iso();                  /// 2026-12-31T10:00:00Z
    string date(int plusDays = 0); /// 2026-12-31
}

interface IPasswordHasher {
    string hash(string password);
    bool verify(string password, string encoded);
    bool outdated(string encoded); /// true when the hash should be renewed with current settings
}

/// Issues and verifies access tokens.
interface ITokenService {
    bool canIssue();
    long ttlSeconds();
    string issue(const Principal p);
    /// Throws an unauthenticated error for invalid or expired tokens.
    Principal verify(string token);
}

interface IRandom {
    string token();                /// 256 bits, hexadecimal
    string password();
}

interface IAuditLog {
    void record(string actor, string action, string target, bool success = true);
    AuditEntry[] recent();         /// newest first
}
