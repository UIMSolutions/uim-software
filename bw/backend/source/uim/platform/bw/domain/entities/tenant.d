/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.tenant;

import uim.platform.bw.domain.types;

@safe:

/// Lifecycle of a tenant: active ↔ suspended (no sign-in, tokens rejected); deletion purges all its data.
enum TenantStatus {
    active,
    suspended
}

/// Customer (company or business unit running its own warehouse) of the multi-tenant service. Every business object, user, role,
/// notification and audit record carries its tenant id; tenants never see each other's data.
/// With XSUAA the tenant is the identity zone (`zid`) of the subscriber.
struct Tenant {
    enum collection = "bw_tenants";

    TenantId id;              /// short key, used at sign-in (lowercase letters, digits, '-')
    string name;
    string description;
    string contactEmail;
    long maxUsers;            /// 0 = unlimited
    long retentionDays = 90;  /// run log entries older than this are purged
    TenantStatus status = TenantStatus.active;
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}

/// Valid tenant key: 2..32 characters a-z, 0-9 and '-', starting with a letter.
bool isValidTenantKey(string key) pure nothrow {
    import std.ascii : isDigit, isLower;

    if (key.length < 2 || key.length > 32 || !key[0].isLower)
        return false;
    foreach (c; key)
        if (!(c.isLower || c.isDigit || c == '-'))
            return false;
    return key[$ - 1] != '-';
}

unittest {
    assert(isValidTenantKey("acme") && isValidTenantKey("bw-eu1"));
    assert(!isValidTenantKey("A") && !isValidTenantKey("1abc") && !isValidTenantKey("acme-") && !isValidTenantKey("ac me"));
}
