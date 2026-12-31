module uim.platform.cve.domain.entities;

import uim.platform.cve.domain.enumerations;

@safe:

/// Administrative fields of every stored record; `version_` drives optimistic locking (ETag / If-Match).
mixin template Record() {
    string id;
    long version_;
    string createdAt;
    string createdBy;
    string modifiedAt;
    string modifiedBy;
}

struct Vulnerability {
    enum collection = "vulnerabilities";
    mixin Record;
    string cveId;
    string title;
    string description;
    string cvssVector;
    double cvssScore = 0;          /// derived from the vector
    Severity severity;             /// derived from the score
    string cwe;
    string product;
    string fixedVersion;
    string reference;
    string publishedOn;            /// yyyy-mm-dd
    bool exploited;                /// known to be exploited in the wild
    VulnerabilityStatus status;
}

struct Asset {
    enum collection = "assets";
    mixin Record;
    string name;
    string product;
    string productVersion;
    string owner;
    Criticality criticality = Criticality.medium;
}

struct Finding {
    enum collection = "findings";
    mixin Record;
    string vulnerabilityId;
    string assetId;
    FindingStatus status;
    string assignee;
    string dueOn;                  /// yyyy-mm-dd
    string comment;
}

struct User {
    enum collection = "users";
    mixin Record;
    string username;
    string displayName;
    string email;
    string language;
    string role;                   /// name of a RoleDefinition
    bool active = true;
    bool mustChangePassword;
    string passwordHash;
    long failedLogins;
    long lockedUntil;              /// unix time
    string lastLoginAt;
}

/// A named set of rights. The built-in roles are part of the program, the others are stored.
struct RoleDefinition {
    enum collection = "roles";
    mixin Record;
    string name;                   /// key used by the users, never changes
    string description;
    Scope[] rights;

    bool builtIn() const { return version_ == 0; }
}

/// A login on one device. Only the hash of the current refresh token is stored.
struct Session {
    enum collection = "sessions";
    mixin Record;
    string userId;
    string refreshHash;
    string previousHash;           /// token before the last rotation; see AuthenticationUseCase.refresh
    long rotatedAt;                /// unix time
    long expiresAt;                /// unix time
}

struct AuditEntry {
    string createdAt;
    string actor;
    string action;
    string target;
    bool success;
}

/// The signed-in caller.
struct Principal {
    string userId;
    string username;
    string displayName;
    string sessionId;
    Scope[] scopes;
    bool mustChangePassword;

    bool has(Scope s) const {
        foreach (x; scopes) if (x == s) return true;
        return false;
    }
}
