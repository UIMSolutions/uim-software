/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.services.authorization;

import std.conv : to;
import uim.platform.defense.domain.enumerations.security : Scope;
import uim.platform.defense.domain.exceptions;
import uim.platform.defense.domain.types.principal : Principal;

@safe:

/// Throws unless the principal is authenticated and holds the scope.
void requireScope(const ref Principal actor, Scope value) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(value))
        throw new AccessDeniedException(value.to!string);
}
