/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.services.tenancy;

import std.conv : to;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// Multi-tenancy settings (configuration "tenancy").
struct TenancyPolicy {
    TenantId providerTenant = defaultTenant;   /// tenant of the platform administrators (XSUAA: the provider zone id)
}

/// True unless the tenant is registered and suspended. Tenants without a registry entry are active: with
/// XSUAA in dedicated mode the zone of the provider subaccount need not be registered.
bool isTenantActive(ITenantRepository tenants, TenantId id) {
    if (tenants is null) return true;
    Tenant t;
    return !tenants.tryFind(id, t) || t.status == TenantStatus.active;
}

/// Throws unless the principal holds the Platform scope and belongs to the provider tenant.
void requirePlatform(const ref Principal actor, const TenancyPolicy policy) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(Scope.Platform) || actor.tenantId != policy.providerTenant)
        throw new AccessDeniedException(Scope.Platform.to!string);
}
