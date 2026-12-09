/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read asset management data
    Edit,      /// maintain technical objects, report notifications, plan and execute orders
    Approve,   /// maintenance decisions: release and close orders, decommission equipment, complete plans
    Admin,     /// identity & access management of the own tenant, audit log, metrics
    Platform   /// tenant onboarding and administration (provider tenant only)
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,                 /// reads all asset management data
    Technician,             /// reports notifications, executes and confirms orders
    MaintenancePlanner,     /// maintains technical objects, spare parts, plans and orders
    MaintenanceSupervisor,  /// planner plus decisions: release / close orders, decommission equipment
    Administrator,          /// everything in the own tenant incl. identity & access management
    PlatformAdministrator   /// administrator plus tenant onboarding (provider tenant only)
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.Technician:
    case Role.MaintenancePlanner:
        return [Scope.Display, Scope.Edit];
    case Role.MaintenanceSupervisor:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    case Role.PlatformAdministrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin, Scope.Platform];
    }
}

/// Roles that may only be held by users of the provider tenant.
bool isProviderRole(Role role) pure nothrow {
    return role == Role.PlatformAdministrator;
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin) && !scopesOf(Role.Administrator).canFind(Scope.Platform));
    assert(scopesOf(Role.PlatformAdministrator).canFind(Scope.Platform));
    assert(scopesOf(Role.MaintenanceSupervisor).canFind(Scope.Approve));
    assert(!scopesOf(Role.MaintenancePlanner).canFind(Scope.Approve));
    assert(scopesOf(Role.Technician).canFind(Scope.Edit));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
    assert(isProviderRole(Role.PlatformAdministrator) && !isProviderRole(Role.Administrator));
}
