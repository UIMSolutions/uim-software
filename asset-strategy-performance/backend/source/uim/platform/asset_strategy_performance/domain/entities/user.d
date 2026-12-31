/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.user;

import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Identity managed by the local identity & access management (IAM).
/// With XSUAA the identities live in the SAP identity provider instead.
struct User {
    enum collection = "asp_users";

    UserId id;
    TenantId tenantId;
    string username;
    string displayName;
    string email;
    string language;          /// preferred UI language (en, de); empty: the browser language
    string passwordHash;
    string[] roles;
    bool active = true;
    long failedLogins;
    string lockedUntil;
    string lastLoginAt;
    string passwordChangedAt;
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}
