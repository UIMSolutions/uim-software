/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,      /// read all tracking data
    Report,       /// post tracking events (carriers, IoT gateways)
    Edit,         /// maintain shipments, deliveries, orders, processes and locations
    Model,        /// maintain tracking models
    Approve,      /// control tower decisions: activate tracking models, cancel documents and processes
    Admin,        /// identity & access management of the own tenant: users, roles, audit log, metrics
    TenantAdmin   /// platform operation: tenants (only effective in the provider tenant)
}

/// Built-in role templates (aligned with xs-security.json role-templates). Tenants define further roles
/// (custom roles) as named sets of scopes; TenantAdmin is never granted by a custom role.
enum Role {
    Viewer,                /// reads all tracking data (customer service, auditors)
    EventReporter,         /// carrier or device account that posts tracking events
    TrackingSpecialist,    /// maintains documents, processes and locations
    ModelDesigner,         /// specialist who also designs tracking models
    ControlTowerManager,   /// all tracking work incl. approvals
    Administrator,         /// everything in the tenant incl. identity & access management
    PlatformOperator       /// tenant administration (provider tenant)
}

/// Scopes granted by a built-in role template.
Scope[] scopesOf(Role role) pure nothrow {
    with (Scope) final switch (role) {
    case Role.Viewer:              return [Display];
    case Role.EventReporter:       return [Display, Report];
    case Role.TrackingSpecialist:  return [Display, Report, Edit];
    case Role.ModelDesigner:       return [Display, Report, Edit, Model];
    case Role.ControlTowerManager: return [Display, Report, Edit, Model, Approve];
    case Role.Administrator:       return [Display, Report, Edit, Model, Approve, Admin];
    case Role.PlatformOperator:    return [Display, TenantAdmin];
    }
}

/// Scopes a tenant administrator may put into a custom role.
bool grantableByTenant(Scope s) pure nothrow {
    return s != Scope.TenantAdmin;
}

/// True if the name is a built-in role template.
bool isBuiltInRole(string name) pure nothrow {
    import std.traits : EnumMembers;
    static foreach (r; EnumMembers!Role)
        if (name == __traits(identifier, EnumMembers!Role[r]))
            return true;
    return false;
}

unittest {
    import std.algorithm.searching : canFind;

    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(!scopesOf(Role.Administrator).canFind(Scope.TenantAdmin));
    assert(scopesOf(Role.ControlTowerManager).canFind(Scope.Approve));
    assert(!scopesOf(Role.EventReporter).canFind(Scope.Edit));
    assert(!scopesOf(Role.TrackingSpecialist).canFind(Scope.Model));
    assert(isBuiltInRole("ControlTowerManager") && !isBuiltInRole("CustomsBroker"));
    assert(!grantableByTenant(Scope.TenantAdmin) && grantableByTenant(Scope.Admin));
}
