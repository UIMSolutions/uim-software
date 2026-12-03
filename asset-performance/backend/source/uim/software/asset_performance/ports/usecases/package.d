/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.ports.usecases;

import uim.software.asset_performance.domain;
import uim.software.asset_performance.application.dtos;

@safe:

/// Driving port: CRUD + query for a business entity.
interface IManageEntity(T) {
    PagedResult!T query(in Principal p, in QueryOptions options);
    T get(in Principal p, string id);
    T create(in Principal p, T entity);
    T update(in Principal p, T entity);
    void remove(in Principal p, string id);
}

/// Driving port: authentication.
interface IAuthenticate {
    LoginResponse login(LoginRequest request);
    Principal principalOf(in Principal tokenPrincipal);
    void changePassword(in Principal p, string currentPassword, string newPassword);
}

/// Driving port: identity & access management.
interface IManageUsers {
    UserDto[] list(in Principal p);
    UserDto get(in Principal p, string id);
    UserDto create(in Principal p, UserDto user, string password);
    UserDto update(in Principal p, UserDto user);
    void resetPassword(in Principal p, string id, string newPassword);
    void remove(in Principal p, string id);
}

/// Driving port: overview / KPIs.
interface IOverview {
    OverviewDto overview(in Principal p);
}
