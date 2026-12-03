/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.dtos;

import uim.software.asset_performance.domain;

@safe:

/// Generic list query (maps to $search, $filter-like params, $orderby, $skip, $top).
struct QueryOptions {
    string search;
    string[string] filters;
    string orderBy = "name";
    bool descending;
    size_t skip;
    size_t top = 200;
}

struct PagedResult(T) {
    T[] items;
    size_t total;
}

struct LoginRequest {
    string username;
    string password;
}

/// Public view of a user: never contains the password hash.
struct UserDto {
    string id;
    string tenantId;
    string username;
    string displayName;
    string email;
    string language = "en";
    string[] roles;
    bool active = true;
    string lastLoginAt;
    string createdAt;
    string modifiedAt;

    static UserDto from(in User u) pure nothrow {
        UserDto d;
        d.id = u.id;
        d.tenantId = u.tenantId;
        d.username = u.username;
        d.displayName = u.displayName;
        d.email = u.email;
        d.language = u.language;
        d.roles = u.roles.dup;
        d.active = u.active;
        d.lastLoginAt = u.lastLoginAt;
        d.createdAt = u.createdAt;
        d.modifiedAt = u.modifiedAt;
        return d;
    }
}

struct LoginResponse {
    string token;
    long expiresAt;
    UserDto user;
    Principal principal;
}

struct OverviewDto {
    size_t[string] counts;
    size_t[string] equipmentByCriticality;
    size_t[string] equipmentByStatus;
    size_t[string] indicatorsByStatus;
    size_t[string] failureModesByRisk;
    size_t openAssessments;
    Indicator[] criticalIndicators;
    FailureMode[] topRisks;
    Equipment[] overdueMaintenance;
    Equipment[] upcomingMaintenance;
    Assessment[] reviewsDue;
}

struct SeedResult {
    size_t inserted;
    size_t skipped;
}
