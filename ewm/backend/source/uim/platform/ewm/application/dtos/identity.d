/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.dtos.identity;

import std.conv : to;
import vibe.data.json : Json;
import uim.platform.ewm.domain;

@safe:

/// Public view of a user (never exposes the password hash).
Json userView(const ref User user, string nowIso) {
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
    j["locked"] = user.lockedUntil.length > 0 && user.lockedUntil > nowIso;
    j["mustChangePassword"] = user.mustChangePassword;
    j["lockedUntil"] = user.lockedUntil;
    j["failedLogins"] = user.failedLogins;
    j["lastLoginAt"] = user.lastLoginAt;
    j["createdAt"] = user.createdAt;
    j["modifiedAt"] = user.modifiedAt;
    return j;
}

/// Own profile (/auth/profile).
Json profileView(const ref User user) {
    auto j = Json.emptyObject;
    j["username"] = user.username;
    j["displayName"] = user.displayName;
    j["email"] = user.email;
    j["language"] = user.language;
    j["lastLoginAt"] = user.lastLoginAt;
    j["passwordChangedAt"] = user.passwordChangedAt;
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
    j["mustChangePassword"] = p.mustChangePassword;
    j["expiresAt"] = p.expiresAt;
    return j;
}
