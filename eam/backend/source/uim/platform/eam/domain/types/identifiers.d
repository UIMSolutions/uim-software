/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.types.identifiers;

@safe:

alias FunctionalLocationId = string;
alias WorkCenterId = string;
alias EquipmentId = string;
alias MaterialBOMId = string;
alias MaintenanceNotificationId = string;
alias MaintenanceOrderId = string;
alias MaintenancePlanId = string;
alias MaintenanceItemId = string;
alias TenantId = string;
alias UserId = string;

/// Provider tenant: owns the platform administration (tenant onboarding) and the bootstrap data of local
/// development. Subscriber tenants are created by a platform administrator or by the SaaS subscription callback.
enum TenantId defaultTenant = "default";

/// Tenant keys: 2 to 36 characters, lower-case letters, digits and hyphens, starting with a letter or digit
/// (usable as a subdomain, see TENANT_HOST_PATTERN of the approuter).
bool isValidTenantKey(string key) pure nothrow {
    if (key.length < 2 || key.length > 36) return false;
    foreach (i, c; key) {
        immutable ok = (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || (c == '-' && i > 0 && i + 1 < key.length);
        if (!ok) return false;
    }
    return true;
}

unittest {
    assert(isValidTenantKey("default") && isValidTenantKey("acme-energy") && isValidTenantKey("t1"));
    assert(!isValidTenantKey("a") && !isValidTenantKey("-acme") && !isValidTenantKey("acme-") && !isValidTenantKey("Acme"));
    assert(!isValidTenantKey("acme_energy") && !isValidTenantKey("acme.energy"));
}
