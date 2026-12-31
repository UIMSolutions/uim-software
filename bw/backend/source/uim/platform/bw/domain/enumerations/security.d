/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,      /// read the whole warehouse model: info objects, providers, data flows, queries, run logs
    Edit,         /// data modeling: info areas, info objects, hierarchies, aDSOs, composite providers, open hub
    Integrate,    /// data integration: data sources, transformations, DTPs, process chains, data flows, APIs
    Analyze,      /// analytics: maintain and execute queries
    Plan,         /// planning: planning models, aggregation levels, functions, sequences, data slices
    Approve,      /// governance: activate and deprecate objects (transport into productive use)
    Admin,        /// identity & access management of the own tenant: users, roles, analysis authorizations, audit
    TenantAdmin   /// platform operation: tenants (only effective in the provider tenant)
}

/// Built-in role templates (aligned with xs-security.json role-templates). Tenants define further roles
/// (custom roles) as named sets of scopes; TenantAdmin is never granted by a custom role.
enum Role {
    Viewer,             /// reads the warehouse model and the run logs (auditors, management)
    Analyst,            /// business analyst: builds and executes queries
    Modeler,            /// data modeler: info objects, aDSOs, composite providers, queries
    DataEngineer,       /// data integration: sources, transformations, DTPs, process chains
    Planner,            /// integrated planning plus analytics
    BwArchitect,        /// all warehouse work incl. activation (approval)
    Administrator,      /// everything in the tenant incl. identity & access management
    PlatformOperator    /// tenant administration (provider tenant)
}

/// Scopes granted by a built-in role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.Analyst:
        return [Scope.Display, Scope.Analyze];
    case Role.Modeler:
        return [Scope.Display, Scope.Edit, Scope.Analyze];
    case Role.DataEngineer:
        return [Scope.Display, Scope.Integrate];
    case Role.Planner:
        return [Scope.Display, Scope.Analyze, Scope.Plan];
    case Role.BwArchitect:
        return [Scope.Display, Scope.Edit, Scope.Integrate, Scope.Analyze, Scope.Plan, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Integrate, Scope.Analyze, Scope.Plan, Scope.Approve, Scope.Admin];
    case Role.PlatformOperator:
        return [Scope.Display, Scope.TenantAdmin];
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
    assert(scopesOf(Role.BwArchitect).canFind(Scope.Approve));
    assert(!scopesOf(Role.Modeler).canFind(Scope.Approve));
    assert(scopesOf(Role.DataEngineer).canFind(Scope.Integrate));
    assert(!scopesOf(Role.Analyst).canFind(Scope.Edit));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Analyze));
    assert(isBuiltInRole("BwArchitect") && !isBuiltInRole("ReportingLead"));
    assert(!grantableByTenant(Scope.TenantAdmin) && grantableByTenant(Scope.Admin));
}
