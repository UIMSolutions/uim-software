/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read security data
    Edit,      /// triage alerts, work on incidents, maintain rules, indicators and log sources
    Approve,   /// activate detection rules, close high / critical incidents, confirm false positives
    Admin      /// identity & access management, metrics
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,         /// auditor: reads all security data
    Analyst,        /// SOC analyst: triage and investigation
    SecurityLead,   /// SOC lead: approves rule activation and incident closure
    Administrator   /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.Analyst:
        return [Scope.Display, Scope.Edit];
    case Role.SecurityLead:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
    assert(scopesOf(Role.SecurityLead).canFind(Scope.Approve));
}
