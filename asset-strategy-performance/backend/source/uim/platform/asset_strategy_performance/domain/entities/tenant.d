/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.tenant;

import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Lifecycle of a tenant: active ↔ suspended (no sign-in, tokens rejected); deletion purges all its data.
enum TenantStatus {
    active,
    suspended
}

/// Customer of the multi-tenant service (own product portfolio). Every business object, user, role,
/// notification and audit record carries its tenant id; tenants never see each other's data.
/// With XSUAA the tenant is the identity zone (`zid`) of the subscriber.
struct Tenant {
    enum collection = "asp_tenants";

    TenantId id;              /// short key, used at sign-in (lowercase letters, digits, '-')
    string name;
    string description;
    string contactEmail;
    long maxUsers;            /// 0 = unlimited
    long retentionDays = 365; /// closed collaborations older than this are purged
    TenantStatus status = TenantStatus.active;
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}

/// Valid tenant key: 2..36 characters a-z, 0-9 and '-', not starting with '-'.
bool isValidTenantKey(string key) pure nothrow {
    import std.ascii : isDigit, isLower;

    if (key.length < 2 || key.length > 36 || key[0] == '-')
        return false;
    foreach (c; key)
        if (!(c.isLower || c.isDigit || c == '-'))
            return false;
    return key[$ - 1] != '-';
}

unittest {
    assert(isValidTenantKey("acme") && isValidTenantKey("plant-eu1"));
    assert(isValidTenantKey("4f2a7c1e-93b0-4d58-8c11-0a7be2d9f613"));      // identity zone of an XSUAA subscriber
    assert(!isValidTenantKey("A") && !isValidTenantKey("-abc") && !isValidTenantKey("acme-") && !isValidTenantKey("ac me"));
}
