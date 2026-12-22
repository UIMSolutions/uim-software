/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.services.authorization;

import std.conv : to;
import uim.platform.bw.domain;

@safe:

/// Throws unless the principal is authenticated and holds the scope.
void requireScope(const ref Principal actor, Scope value) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(value))
        throw new AccessDeniedException(value.to!string);
}

/// Scopes that allow contributing content (any edit scope of the warehouse areas).
enum Scope[] contributorScopes = [Scope.Edit, Scope.Integrate, Scope.Analyze, Scope.Plan];

/// True if the principal holds at least one contributor scope.
bool isContributor(const ref Principal actor) {
    foreach (s; contributorScopes)
        if (actor.has(s)) return true;
    return false;
}

/// Throws unless the principal is authenticated and holds at least one contributor scope (file storage).
void requireContributor(const ref Principal actor) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!isContributor(actor))
        throw new AccessDeniedException(Scope.Edit.to!string);
}
