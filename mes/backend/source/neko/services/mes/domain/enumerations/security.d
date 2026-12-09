/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read manufacturing data
    Edit,      /// create / change / delete data, execute operations, post confirmations and consumptions
    Approve,   /// supervisor decisions: order release and close, usage decisions, batch release, reversals
    Admin      /// identity & access management, metrics
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,                 /// reads all manufacturing data
    ProductionOperator,     /// executes operations, confirms yield and scrap, records results and downtimes
    ProductionSupervisor,   /// operator plus release / close orders, usage decisions, batch release, reversals
    Administrator           /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.ProductionOperator:
        return [Scope.Display, Scope.Edit];
    case Role.ProductionSupervisor:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(scopesOf(Role.ProductionSupervisor).canFind(Scope.Approve));
    assert(!scopesOf(Role.ProductionOperator).canFind(Scope.Approve));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
}
