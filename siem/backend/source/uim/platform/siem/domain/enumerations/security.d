/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.enumerations.security;

@safe:

/// Authorization scopes (aligned with XSUAA scopes `$XSAPPNAME.<Scope>`).
enum Scope {
    Display,   /// read materials management data
    Edit,      /// maintain master data, requisitions and orders, post goods receipts
    Approve,   /// purchasing decisions: release requisitions and orders, close orders, reverse goods receipts
    Admin      /// identity & access management, metrics
}

/// Role templates (aligned with xs-security.json role-templates).
enum Role {
    Viewer,              /// reads all materials management data
    WarehouseClerk,      /// posts goods receipts and returns, maintains stock and storage locations
    Buyer,               /// maintains master data, requisitions, purchase orders and info records
    PurchasingManager,   /// buyer plus release of requisitions and orders, closing, reversals
    Administrator        /// everything incl. identity & access management
}

/// Scopes granted by a role template.
Scope[] scopesOf(Role role) pure nothrow {
    final switch (role) {
    case Role.Viewer:
        return [Scope.Display];
    case Role.WarehouseClerk:
    case Role.Buyer:
        return [Scope.Display, Scope.Edit];
    case Role.PurchasingManager:
        return [Scope.Display, Scope.Edit, Scope.Approve];
    case Role.Administrator:
        return [Scope.Display, Scope.Edit, Scope.Approve, Scope.Admin];
    }
}

unittest {
    import std.algorithm.searching : canFind;
    assert(scopesOf(Role.Administrator).canFind(Scope.Admin));
    assert(scopesOf(Role.PurchasingManager).canFind(Scope.Approve));
    assert(!scopesOf(Role.Buyer).canFind(Scope.Approve));
    assert(scopesOf(Role.WarehouseClerk).canFind(Scope.Edit));
    assert(!scopesOf(Role.Viewer).canFind(Scope.Edit));
}
