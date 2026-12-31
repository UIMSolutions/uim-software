/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.role;

import uim.platform.defense.domain.types;

@safe:

/// Role of the local IAM: a named set of rights (scopes) that administrators assign to users.
/// The built-in roles (enum Role) are fixed; all others are stored and managed per tenant.
struct RoleDefinition {
    enum collection = "defense_roles";

    string id;           /// see idOf: role names are unique per tenant, regardless of case
    TenantId tenantId;
    string name;
    string description;
    string[] scopes;     /// names of Scope members
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;

    static string idOf(TenantId tenant, string name) pure {
        import std.string : toLower;
        return tenant ~ ":" ~ name.toLower;
    }
}
