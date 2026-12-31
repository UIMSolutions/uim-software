/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.services.tenancy;

import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Answers tenant questions of the other use cases and the request pipeline: is a tenant allowed to work,
/// which tenant operates the platform, how many users may a tenant have.
///
/// With the local IAM every tenant must be registered and active. With XSUAA the subscriptions are managed by
/// the SAP SaaS registry, so tenants that are not registered here are accepted; registered ones can still be
/// suspended.
class TenantDirectory {
    private ITenantRepository tenants;
    private TenantId provider;
    private bool strict;
    private bool[TenantId] seen;     /// tenants without a registration that used the service (XSUAA)

    this(ITenantRepository tenants, TenantId providerTenant, bool strictRegistry) {
        this.tenants = tenants;
        this.provider = providerTenant;
        this.strict = strictRegistry;
    }

    TenantId providerTenant() const {
        return provider;
    }

    bool isProvider(TenantId id) const {
        return id == provider;
    }

    bool exists(TenantId id) {
        Tenant ignored;
        return tenants.tryFind(id, ignored);
    }

    /// True if principals of the tenant may sign in and call the API.
    bool isActive(TenantId id) {
        Tenant t;
        if (!tenants.tryFind(id, t)) {
            if (!strict) seen[id] = true;
            return !strict;
        }
        return t.status == TenantStatus.active;
    }

    /// Display name of a tenant (the key if it is not registered).
    string nameOf(TenantId id) {
        Tenant t;
        return tenants.tryFind(id, t) && t.name.length ? t.name : id;
    }

    /// Maximum number of users of a tenant (0 = unlimited).
    long maxUsers(TenantId id) {
        Tenant t;
        return tenants.tryFind(id, t) ? t.maxUsers : 0;
    }

    /// Event retention of a tenant in days.
    long retentionDays(TenantId id) {
        Tenant t;
        return tenants.tryFind(id, t) && t.retentionDays > 0 ? t.retentionDays : 365;
    }

    /// Tenants the housekeeping works for: all registered ones and, with XSUAA, the subscribers that have used
    /// the service since it was started.
    TenantId[] withData() {
        auto result = ids();
        foreach (id; seen.byKey)
            if (!exists(id)) result ~= id;
        return result;
    }

    /// Keys of all registered tenants.
    TenantId[] ids() {
        TenantId[] result;
        foreach (t; tenants.findAll())
            result ~= t.id;
        return result;
    }
}
