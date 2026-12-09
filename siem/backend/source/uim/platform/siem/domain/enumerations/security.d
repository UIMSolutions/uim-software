/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,      /// read security events, alerts, incidents, rules, assets and threat intelligence
    Edit,         /// triage: ingest events, work on alerts, maintain assets and threat indicators
    Respond,      /// incident response: create and work on incidents, escalate alerts
    Engineer,     /// detection engineering: maintain correlation rules
    Approve,      /// SOC decisions: enable correlation rules, close incidents, revoke indicators, decommission assets
    Admin,        /// identity & access management of the own tenant: users, roles, audit log, metrics
    TenantAdmin   /// platform operation: tenants (only effective in the provider tenant)
}

/// Built-in role templates (aligned with xs-security.json role-templates). Tenants define further roles
/// (custom roles) as named sets of scopes; TenantAdmin is never granted by a custom role.
enum Role {
    Viewer,              /// reads all security data (auditors, management)
    SecurityAnalyst,     /// L1/L2 analyst: triages alerts, ingests events, maintains assets and indicators
    IncidentResponder,   /// analyst plus incident response
    DetectionEngineer,   /// analyst plus correlation rule engineering
    SocManager,          /// all SOC work incl. approvals
    Administrator,       /// everything in the tenant incl. identity & access management
    PlatformOperator     /// tenant administration (provider tenant)
}

/// Scopes granted by a built-in role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.SecurityAnalyst:
        return [Scope.Display, Scope.Edit];
    case Role.IncidentResponder:
        return [Scope.Display, Scope.Edit, Scope.Respond];
    case Role.DetectionEngineer:
        return [Scope.Display, Scope.Edit, Scope.Engineer];
    case Role.SocManager:
        return [Scope.Display, Scope.Edit, Scope.Respond, Scope.Engineer, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Respond, Scope.Engineer, Scope.Approve, Scope.Admin];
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
    assert(scopesOf(Role.SocManager).canFind(Scope.Approve));
    assert(!scopesOf(Role.SecurityAnalyst).canFind(Scope.Respond));
    assert(scopesOf(Role.DetectionEngineer).canFind(Scope.Engineer));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
    assert(isBuiltInRole("SocManager") && !isBuiltInRole("ThreatHunter"));
    assert(!grantableByTenant(Scope.TenantAdmin) && grantableByTenant(Scope.Admin));
}
