/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read business data
    Edit,      /// create / change / delete business data
    Approve,   /// release quality gate: approve releases, cancel or revert deployments
    Admin      /// identity & access management
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,          /// reads all lifecycle data
    Contributor,     /// plans and executes: solutions, projects, tasks, tests, defects, deployments
    ReleaseManager,  /// approves releases (quality gate)
    Administrator    /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.Contributor:
        return [Scope.Display, Scope.Edit];
    case Role.ReleaseManager:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
}
