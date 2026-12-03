/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.user;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// A local identity (IAM). Not used when users come from XSUAA.
struct User {
    enum collection = "users";
    enum idPrefix = "usr";

    UserId id;
    TenantId tenantId;
    string username;
    string displayName;
    string email;
    string language = "en";
    string[] roles;
    bool active = true;
    string passwordHash;
    string lastLoginAt;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
