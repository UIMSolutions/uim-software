/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.ports.usecases;

import vibe.data.json : Json;
import uim.platform.defense.application.dtos.identity : LoginResult;
import uim.platform.defense.domain;
import uim.platform.defense.ports.services : AuditEvent;

@safe:

/// Query options of list reports (search, filter, sort, paging).
struct ListQuery {
    string search;
    string status;
    string orderBy;
    bool descending;
    size_t skip;
    size_t top = 100;
    string[string] filters;
}

/// One page of results.
struct Page(T) {
    T[] items;
    size_t total;
}

/// Driving port: CRUD use case of a business entity.
interface IManageEntities(T) if (isEntity!T) {
    Page!T list(const ref Principal actor, ListQuery query);
    T get(const ref Principal actor, string id);
    T create(const ref Principal actor, Json payload);
    T update(const ref Principal actor, string id, Json payload);
    void remove(const ref Principal actor, string id);
    /// Status distribution for the launchpad KPIs.
    size_t[string] statusCounts(const ref Principal actor);
}

/// Driving port: sign-in, tokens and the own password (local IAM).
interface IAuthentication {
    /// Verifies an access token and returns the acting principal with its current rights.
    Principal authenticate(string token);
    LoginResult login(string username, string password);
    LoginResult refresh(const ref Principal actor);
    void logout(const ref Principal actor);
    /// All sessions of the user end; the result carries the token of a new one.
    LoginResult changePassword(const ref Principal actor, string currentPassword, string newPassword);
}

/// Driving port: own profile of the signed-in user.
interface IManageProfile {
    User get(const ref Principal actor);
    /// Applies displayName, email and language if present; everything else is ignored.
    User update(const ref Principal actor, Json payload);
}

/// Driving port: administration of users (scope Admin).
interface IManageUsers {
    User[] list(const ref Principal actor);
    User get(const ref Principal actor, UserId id);
    User create(const ref Principal actor, Json payload);
    User update(const ref Principal actor, UserId id, Json payload);
    void remove(const ref Principal actor, UserId id);
    AuditEvent[] auditTrail(const ref Principal actor, size_t max);
}

/// Driving port: administration of roles and their rights (scope Admin). Built-in roles are read-only.
interface IManageRoles {
    RoleDefinition[] list(const ref Principal actor);
    RoleDefinition get(const ref Principal actor, string name);
    /// Number of users per role name.
    size_t[string] assignments(const ref Principal actor);
    RoleDefinition create(const ref Principal actor, Json payload);
    RoleDefinition update(const ref Principal actor, string name, Json payload);
    void remove(const ref Principal actor, string name);
}

/// Driving port: launchpad KPIs and alerts.
interface IOverview {
    Json overview(const ref Principal actor);
}
