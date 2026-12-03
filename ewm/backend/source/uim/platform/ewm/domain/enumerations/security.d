/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read warehouse data
    Edit,      /// create / change / delete warehouse data, execute warehouse tasks
    Approve,   /// supervisor postings: goods issue, physical inventory differences
    Admin      /// identity & access management, metrics
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,            /// reads all warehouse data
    WarehouseClerk,    /// receiving, putaway, picking, packing, counting
    ShiftSupervisor,   /// clerk plus goods issue and inventory difference posting
    Administrator      /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.WarehouseClerk:
        return [Scope.Display, Scope.Edit];
    case Role.ShiftSupervisor:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(scopesOf(Role.ShiftSupervisor).canFind(Scope.Approve));
    assert(!scopesOf(Role.WarehouseClerk).canFind(Scope.Approve));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
}
