/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.types.principal;

import std.algorithm.searching : canFind;
import uim.software.asset_performance.domain.types.ids;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// The authenticated subject of a request (local JWT or XSUAA token).
struct Principal {
    UserId userId;
    string username;
    string displayName;
    string email;
    TenantId tenant;
    string[] roles;
    string language = "en";
    string authSource = "local";

    bool hasRole(string role) const pure nothrow {
        return roles.canFind(role);
    }

    bool hasRole(Role role) const pure nothrow {
        return hasRole(cast(string) role);
    }

    bool isAnonymous() const pure nothrow {
        return username.length == 0;
    }
}
