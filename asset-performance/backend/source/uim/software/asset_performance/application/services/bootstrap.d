/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.services.bootstrap;

import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;

@safe:

/// Creates the initial administrator when the user store is empty.
/// Returns the password that was set (generated when none was configured), or null.
string ensureInitialAdmin(IUserRepository users, IPasswordHasher hasher, IClock clock,
        string username, string password, string tenant, string delegate() @safe generatePassword) {
    if (users.countAll() > 0) return null;
    immutable pw = password.length ? password : generatePassword();
    User u;
    u.id = "usr-" ~ username;
    u.tenantId = tenant;
    u.username = username;
    u.displayName = "Administrator";
    u.roles = [cast(string) Role.display, Role.edit, Role.admin];
    u.passwordHash = hasher.hash(pw);
    u.createdBy = "bootstrap";
    u.createdAt = clock.nowIso();
    u.modifiedAt = u.createdAt;
    users.save(u);
    return pw;
}
