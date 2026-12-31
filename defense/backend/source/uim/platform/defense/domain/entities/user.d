/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.user;

import uim.platform.defense.domain.types;

@safe:

/// Identity managed by the local identity & access management (IAM).
/// With XSUAA the identities live in the SAP identity provider instead.
struct User {
    enum collection = "defense_users";

    UserId id;
    TenantId tenantId;
    string username;
    string displayName;
    string email;
    string language = "en";
    string passwordHash;
    string[] roles;
    bool active = true;
    long failedLogins;
    string lockedUntil;
    string lastLoginAt;
    string passwordChangedAt;
    bool mustChangePassword;   /// set for passwords chosen by an administrator
    long sessionEpoch;         /// raised to invalidate every token issued before
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}
