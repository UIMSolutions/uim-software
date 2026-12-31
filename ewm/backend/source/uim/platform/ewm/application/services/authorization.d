/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.services.authorization;

import std.conv : to;
import uim.platform.ewm.domain;

@safe:

/// True while the lock of a user account is in effect.
bool isLocked(const ref User user, string nowIso) {
    return user.lockedUntil.length > 0 && user.lockedUntil > nowIso;
}

/// Throws unless the principal is authenticated and holds the scope.
void requireScope(const ref Principal actor, Scope value) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(value))
        throw new AccessDeniedException(value.to!string);
}
