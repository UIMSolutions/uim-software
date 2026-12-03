/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read planning data
    Edit,      /// create / change / delete planning data
    Approve,   /// planning sign-off: approve plans, adopt scenarios, close S&OP cycles
    Admin      /// identity & access management
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,           /// reads all planning data
    Planner,          /// demand, supply, inventory and response planning, scenarios, collaboration
    PlanningManager,  /// planning sign-off (approve plans, adopt scenarios, executive S&OP review)
    Administrator     /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.Planner:
        return [Scope.Display, Scope.Edit];
    case Role.PlanningManager:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(scopesOf(Role.PlanningManager).canFind(Scope.Approve));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
}
