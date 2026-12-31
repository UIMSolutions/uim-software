/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.user;

import uim.platform.etd.domain.types;

@safe:

/// Identity managed by the local identity & access management (IAM).
/// With XSUAA the identities live in the SAP identity provider instead.
struct User {
    enum collection = "etd_users";

    UserId id;
    TenantId tenantId;
    string username;
    string displayName;
    string email;
    string language;            /// preferred language; empty = the browser decides
    string passwordHash;
    string[] roles;
    bool active = true;
    long failedLogins;
    string lockedUntil;
    string lastLoginAt;
    string passwordChangedAt;
    bool mustChangePassword;    /// set by an administrator with an initial or reset password
    long tokenVersion;          /// raised to end all sessions; tokens carry the version they were issued with
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;

    /// Locked after failed sign-ins; the lock ends by itself at `lockedUntil`.
    bool isLocked(string nowIso) const {
        return lockedUntil.length > 0 && lockedUntil > nowIso;
    }
}
