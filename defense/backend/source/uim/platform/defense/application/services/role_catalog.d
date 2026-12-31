/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.services.role_catalog;

import std.algorithm : canFind, sort;
import uim.platform.defense.domain;
import uim.platform.defense.ports.repositories : IRoleRepository;

@safe:

/// Built-in and custom roles of a tenant and the rights they grant.
class RoleCatalog {
    private IRoleRepository roles;

    this(IRoleRepository roles) {
        this.roles = roles;
    }

    /// Built-in roles first, then the custom roles by name.
    RoleDefinition[] all(TenantId tenant) {
        auto custom = roles.findAll(tenant);
        custom.sort!((a, b) => a.name < b.name);
        return builtInRoles() ~ custom;
    }

    /// Finds a role by its exact name.
    bool tryFind(TenantId tenant, string name, out RoleDefinition role) {
        foreach (r; builtInRoles())
            if (r.name == name) {
                role = r;
                return true;
            }
        RoleDefinition found;
        if (!roles.tryFind(tenant, name, found) || found.name != name) return false;
        role = found;
        return true;
    }

    /// Union of the rights of several roles; unknown roles grant nothing.
    Scope[] scopesOf(TenantId tenant, const(string)[] names) {
        Scope[] result;
        foreach (name; names) {
            RoleDefinition role;
            if (!tryFind(tenant, name, role)) continue;
            string[] ignored;
            foreach (s; parseScopes(role.scopes, ignored))
                if (!result.canFind(s)) result ~= s;
        }
        return result;
    }

    /// True if the user may sign in and holds the Admin right.
    bool isAdministrator(const ref User user) {
        return user.active && scopesOf(user.tenantId, user.roles).canFind(Scope.Admin);
    }
}
