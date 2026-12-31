/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.role;

import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Custom role of a tenant: a named set of scopes, assigned to users like the built-in role templates.
/// The name is the key of the assignment and cannot be changed after creation.
struct RoleDefinition {
    enum collection = "asp_roles";

    RoleId id;
    TenantId tenantId;
    string name;              /// PascalCase, unique in the tenant, never the name of a built-in role
    string description;
    string[] scopes;          /// Scope names
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}

/// Valid role name: 3..40 characters, a letter first, then letters, digits, '_' or '-'.
bool isValidRoleName(string name) pure nothrow {
    import std.ascii : isAlpha, isAlphaNum;

    if (name.length < 3 || name.length > 40 || !name[0].isAlpha)
        return false;
    foreach (c; name)
        if (!(c.isAlphaNum || c == '_' || c == '-'))
            return false;
    return true;
}

unittest {
    assert(isValidRoleName("CustomsBroker") && isValidRoleName("Tier-2_Planner"));
    assert(!isValidRoleName("ab") && !isValidRoleName("1Broker") && !isValidRoleName("Customs Broker"));
}
