/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.dtos.identity;

import std.conv : to;
import vibe.data.json : Json;
import uim.platform.defense.domain;
import uim.platform.defense.ports.services : IssuedToken;

@safe:

/// Result of a sign-in, token refresh or password change.
struct LoginResult {
    IssuedToken token;
    User user;
    Principal principal;
}

/// Public view of a role and the scopes it grants.
Json roleView(const ref RoleDefinition role) {
    auto j = Json.emptyObject;
    j["name"] = role.name;
    j["description"] = role.description;
    j["builtIn"] = isBuiltInRole(role.name);
    auto scopes = Json.emptyArray;
    foreach (s; role.scopes) scopes ~= Json(s);
    j["scopes"] = scopes;
    return j;
}

/// Public view of a user (never exposes the password hash).
Json userView(const ref User user) {
    auto j = Json.emptyObject;
    j["id"] = user.id;
    j["tenantId"] = user.tenantId;
    j["username"] = user.username;
    j["displayName"] = user.displayName;
    j["email"] = user.email;
    j["language"] = user.language;
    auto roles = Json.emptyArray;
    foreach (r; user.roles) roles ~= Json(r);
    j["roles"] = roles;
    j["active"] = user.active;
    j["locked"] = user.lockedUntil.length > 0;
    j["lockedUntil"] = user.lockedUntil;
    j["mustChangePassword"] = user.mustChangePassword;
    j["failedLogins"] = user.failedLogins;
    j["lastLoginAt"] = user.lastLoginAt;
    j["createdAt"] = user.createdAt;
    j["modifiedAt"] = user.modifiedAt;
    return j;
}

/// Public view of the authenticated principal (/auth/me).
Json principalView(const ref Principal p) {
    auto j = Json.emptyObject;
    j["id"] = p.userId;
    j["username"] = p.username;
    j["displayName"] = p.displayName;
    j["tenantId"] = p.tenantId;
    auto roles = Json.emptyArray;
    foreach (r; p.roles) roles ~= Json(r);
    j["roles"] = roles;
    auto scopes = Json.emptyArray;
    foreach (s; p.scopes) scopes ~= Json(s.to!string);
    j["scopes"] = scopes;
    j["expiresAt"] = p.expiresAt;
    j["mustChangePassword"] = p.mustChangePassword;
    return j;
}
