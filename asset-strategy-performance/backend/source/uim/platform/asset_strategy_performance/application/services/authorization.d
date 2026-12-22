/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.services.authorization;

import std.conv : to;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// Throws unless the principal is authenticated and holds the scope.
void requireScope(const ref Principal actor, Scope value) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(value))
        throw new AccessDeniedException(value.to!string);
}
