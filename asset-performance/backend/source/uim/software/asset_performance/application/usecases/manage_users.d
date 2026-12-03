/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.usecases.manage_users;

import std.algorithm : canFind, count, filter, map, sort;
import std.array : array;
import std.string : strip, toLower;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.application.services;

@safe:

/// Identity & access management for local users (tenant-scoped, APM.Admin only).
class ManageUsersUseCase : IManageUsers {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private IClock clock;
    private IIdGenerator ids;

    this(IUserRepository users, IPasswordHasher hasher, IClock clock, IIdGenerator ids) {
        this.users = users;
        this.hasher = hasher;
        this.clock = clock;
        this.ids = ids;
    }

    UserDto[] list(in Principal p) {
        demand(p, Permission.administer);
        auto all = users.findAll(p.tenant);
        all.sort!((a, b) => a.username < b.username);
        return all.map!(u => UserDto.from(u)).array;
    }

    UserDto get(in Principal p, string id) {
        demand(p, Permission.administer);
        return UserDto.from(load(p, id));
    }

    UserDto create(in Principal p, UserDto dto, string password) {
        demand(p, Permission.administer);
        User u;
        u.id = ids.next(User.idPrefix);
        u.tenantId = p.tenant;
        u.username = dto.username.strip.toLower;
        u.displayName = dto.displayName;
        u.email = dto.email;
        u.language = dto.language.length ? dto.language : "en";
        u.roles = dto.roles.length ? dto.roles.dup : [cast(string) Role.display];
        u.active = dto.active;
        u.createdBy = p.username;
        u.createdAt = clock.nowIso();
        u.modifiedBy = p.username;
        u.modifiedAt = u.createdAt;
        auto errors = EntityValidator.validate(u) ~ EntityValidator.validatePassword(password);
        if (errors.length) throw new ValidationException(errors);
        User existing;
        if (users.tryFindByUsername(u.username, existing)) throw new ConflictException("Username already exists");
        u.passwordHash = hasher.hash(password);
        users.save(u);
        return UserDto.from(u);
    }

    UserDto update(in Principal p, UserDto dto) {
        demand(p, Permission.administer);
        auto u = load(p, dto.id);
        immutable isSelf = u.username == p.username;
        if (isSelf && !dto.active) throw new ValidationException(["active:self"]);
        if (isSelf && !dto.roles.canFind(cast(string) Role.admin)) throw new ValidationException(["roles:selfAdmin"]);
        if (u.roles.canFind(cast(string) Role.admin) && (!dto.roles.canFind(cast(string) Role.admin) || !dto.active))
            ensureAnotherAdmin(p, u.id);
        u.displayName = dto.displayName;
        u.email = dto.email;
        if (dto.language.length) u.language = dto.language;
        u.roles = dto.roles.dup;
        u.active = dto.active;
        u.modifiedBy = p.username;
        u.modifiedAt = clock.nowIso();
        auto errors = EntityValidator.validate(u);
        if (errors.length) throw new ValidationException(errors);
        users.save(u);
        return UserDto.from(u);
    }

    void resetPassword(in Principal p, string id, string newPassword) {
        demand(p, Permission.administer);
        auto u = load(p, id);
        auto errors = EntityValidator.validatePassword(newPassword);
        if (errors.length) throw new ValidationException(errors);
        u.passwordHash = hasher.hash(newPassword);
        u.modifiedBy = p.username;
        u.modifiedAt = clock.nowIso();
        users.save(u);
    }

    void remove(in Principal p, string id) {
        demand(p, Permission.administer);
        auto u = load(p, id);
        if (u.username == p.username) throw new ValidationException(["id:self"]);
        if (u.roles.canFind(cast(string) Role.admin)) ensureAnotherAdmin(p, u.id);
        users.remove(p.tenant, id);
    }

    private User load(in Principal p, string id) {
        User u;
        if (!users.tryFind(p.tenant, id, u)) throw new NotFoundException("User");
        return u;
    }

    private void ensureAnotherAdmin(in Principal p, string exceptId) {
        immutable others = users.findAll(p.tenant)
            .filter!(x => x.id != exceptId && x.active && x.roles.canFind(cast(string) Role.admin)).count;
        if (others == 0) throw new ValidationException(["roles:lastAdmin"]);
    }
}
