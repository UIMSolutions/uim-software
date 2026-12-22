/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.services.role_resolver;

import std.algorithm.searching : canFind;
import std.conv : ConvException, to;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Resolves role names (built-in templates and custom roles of the tenant) into scopes.
class RoleResolver {
    private IRoleRepository roles;

    this(IRoleRepository roles) {
        this.roles = roles;
    }

    /// True if the name is a built-in role or a custom role of the tenant.
    bool isKnown(TenantId tenant, string name) {
        RoleDefinition ignored;
        return isBuiltInRole(name) || (roles !is null && roles.tryFindByName(tenant, name, ignored));
    }

    /// Scopes of a single role (empty for unknown names). Custom roles never grant TenantAdmin.
    Scope[] scopesOfRole(TenantId tenant, string name) {
        if (isBuiltInRole(name))
            return scopesOf(name.to!Role);
        Scope[] result;
        RoleDefinition role;
        if (roles is null || !roles.tryFindByName(tenant, name, role))
            return result;
        foreach (s; role.scopes) {
            try {
                auto value = s.to!Scope;
                if (grantableByTenant(value) && !result.canFind(value))
                    result ~= value;
            } catch (ConvException) {
            }
        }
        return result;
    }

    /// Union of the scopes of all roles of a user.
    Scope[] scopesOfRoles(TenantId tenant, const string[] names) {
        Scope[] result;
        foreach (name; names)
            foreach (s; scopesOfRole(tenant, name))
                if (!result.canFind(s))
                    result ~= s;
        return result;
    }

    /// Principal of a user: identity, tenant, roles and the scopes they grant.
    Principal principalOf(const ref User user) {
        Principal p;
        p.userId = user.id;
        p.username = user.username;
        p.displayName = user.displayName.length ? user.displayName : user.username;
        p.tenantId = user.tenantId;
        p.roles = user.roles.dup;
        p.scopes = scopesOfRoles(user.tenantId, user.roles);
        return p;
    }
}
