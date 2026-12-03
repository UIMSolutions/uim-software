module uim.platform.defense.application.services.authorization;

import std.conv : to;
import uim.platform.defense.domain;

@safe:

/// Throws unless the principal is authenticated and holds the scope.
void requireScope(const ref Principal actor, Scope value) {
    if (!actor.authenticated)
        throw new AuthenticationException();
    if (!actor.has(value))
        throw new AccessDeniedException(value.to!string);
}
