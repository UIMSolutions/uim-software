/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.services.access_policy;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Role-based access control. Role hierarchy: APM.Admin > APM.Edit > APM.Display.
struct AccessPolicy {
    static bool allows(in Principal p, Permission permission) pure nothrow {
        if (p.isAnonymous) return false;
        immutable admin = p.hasRole(Role.admin);
        immutable edit = admin || p.hasRole(Role.edit);
        immutable display = edit || p.hasRole(Role.display);
        final switch (permission) {
            case Permission.read: return display;
            case Permission.write: return edit;
            case Permission.administer: return admin;
        }
    }

    /// Roles granted implicitly by the hierarchy (used for the UI).
    static string[] effectiveRoles(in Principal p) pure nothrow {
        string[] r;
        if (allows(p, Permission.read)) r ~= Role.display;
        if (allows(p, Permission.write)) r ~= Role.edit;
        if (allows(p, Permission.administer)) r ~= Role.admin;
        return r;
    }
}
