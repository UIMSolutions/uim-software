/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,      /// read all project data
    Collaborate,  /// project team: confirm activities, report milestones
    Edit,         /// planning and controlling: projects, WBS elements, costs, budgets
    Approve,      /// decisions: release, lock and close projects; approve, release and lock budgets
    Admin,        /// identity & access management of the own tenant: users, roles, audit log, metrics
    TenantAdmin   /// platform operation: tenants (only effective in the provider tenant)
}

/// Built-in role templates (aligned with xs-security.json role-templates). Tenants define further roles
/// (custom roles) as named sets of scopes; TenantAdmin is never granted by a custom role.
enum Role {
    Viewer,            /// reads all project data (management, auditors)
    TeamMember,        /// project team: confirms work and reports milestones
    ProjectPlanner,    /// maintains structure, schedule, costs and budgets
    ProjectManager,    /// planning plus all decisions (release, budget approval, closing)
    Administrator,     /// everything in the tenant incl. identity & access management
    PlatformOperator   /// tenant administration (provider tenant)
}

/// Scopes granted by a built-in role template.
Scope[] scopesOf(Role role) pure nothrow {
    with (Scope) final switch (role) {
    case Role.Viewer:              return [Display];
    case Role.TeamMember:          return [Display, Collaborate];
    case Role.ProjectPlanner: return [Display, Collaborate, Edit];
    case Role.ProjectManager:        return [Display, Collaborate, Edit, Approve];
    case Role.Administrator:       return [Display, Collaborate, Edit, Approve, Admin];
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
    assert(scopesOf(Role.ProjectManager).canFind(Scope.Approve));
    assert(!scopesOf(Role.TeamMember).canFind(Scope.Edit));
    assert(!scopesOf(Role.ProjectPlanner).canFind(Scope.Approve));
    assert(isBuiltInRole("ProjectManager") && !isBuiltInRole("ShiftLead"));
    assert(!grantableByTenant(Scope.TenantAdmin) && grantableByTenant(Scope.Admin));
}
