/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.types.principal;

import std.algorithm.searching : canFind;
import uim.platform.ewm.domain.enumerations.security : Scope;
import uim.platform.ewm.domain.types.identifiers;

@safe:

/// The authenticated identity acting on the system (value object).
struct Principal {
    UserId userId;
    string username;
    string displayName;
    TenantId tenantId;
    string[] roles;
    Scope[] scopes;
    string tokenId;
    long expiresAt;
    long signedInAt;            /// unix time of the password sign-in; refreshed tokens keep it
    long tokenVersion;
    bool mustChangePassword;

    bool authenticated() const {
        return userId.length > 0;
    }

    bool has(Scope value) const {
        return scopes.canFind(value);
    }
}
