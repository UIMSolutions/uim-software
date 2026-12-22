/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.manage_users;

import std.algorithm : canFind, count, filter, sort;
import std.array : array, join, split;
import std.conv : to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.dtos;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.application.usecases.authentication : AuthPolicy, AuthenticationUseCase;
import uim.platform.asset_strategy_performance.application.usecases.notifications;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Identity & access management of a tenant: users and their role assignments (scope Admin).
/// Roles are built-in templates or custom roles of the tenant; PlatformOperator is only assigned by platform
/// operators in the provider tenant.
class ManageUsersUseCase {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private AuthPolicy policy;
    private RoleResolver resolver;
    private TenantDirectory tenants;
    private NotificationsUseCase notifier;

    this(IUserRepository users, IPasswordHasher hasher, IAuditLog audit, IClock clock, IIdGenerator ids,
        AuthPolicy policy, RoleResolver resolver, TenantDirectory tenants, NotificationsUseCase notifier = null) {
        this.users = users;
        this.hasher = hasher;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
        this.policy = policy;
        this.resolver = resolver;
        this.tenants = tenants;
        this.notifier = notifier;
    }

    User[] list(const ref Principal actor) {
        requireScope(actor, Scope.Admin);
        auto result = users.findAll(actor.tenantId);
        result.sort!((a, b) => a.username < b.username);
        return result;
    }

    User get(const ref Principal actor, UserId id) {
        requireScope(actor, Scope.Admin);
        return load(actor, id);
    }

    /// Usernames and display names of the active users of the tenant (assignee value help, scope Display).
    Json directory(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        auto arr = Json.emptyArray;
        auto all = users.findAll(actor.tenantId);
        all.sort!((a, b) => a.username < b.username);
        foreach (u; all) {
            if (!u.active) continue;
            auto j = Json.emptyObject;
            j["username"] = u.username;
            j["displayName"] = u.displayName.length ? u.displayName : u.username;
            arr ~= j;
        }
        return arr;
    }

    User create(const ref Principal actor, Json payload) {
        requireScope(actor, Scope.Admin);
        FieldError[] errors;
        User user;
        user.tenantId = actor.tenantId;
        user.username = str(payload, "username").strip.toLower;
        user.displayName = str(payload, "displayName").strip;
        user.email = str(payload, "email").strip;
        user.language = str(payload, "language", "");
        user.roles = parseRoles(actor, payload, errors);
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;
        if (!isValidUsername(user.username))
            errors ~= FieldError("username", "validation.username");
        User existing;
        if (user.username.length && users.tryFindByUsername(actor.tenantId, user.username, existing))
            errors ~= FieldError("username", "validation.usernameTaken");
        if (user.email.length && !AuthenticationUseCase.isPlausibleEmail(user.email))
            errors ~= FieldError("email", "validation.email");
        auto password = str(payload, "password");
        errors ~= checkPassword(password, user.username, policy.minPasswordLength);
        if (errors.length) throw new ValidationException(errors);
        immutable limit = tenants.maxUsers(actor.tenantId);
        if (limit > 0 && users.findAll(actor.tenantId).length >= limit)
            throw new ConflictException("error.userLimit", [limit.to!string]);
        user.id = ids.next("users");
        user.passwordHash = hasher.hash(password);
        user.createdBy = actor.username;
        user.createdAt = clock.nowIso();
        user.modifiedBy = user.createdBy;
        user.modifiedAt = user.createdAt;
        user.passwordChangedAt = user.createdAt;
        users.save(user);
        record(actor, "create", user.username, "roles=" ~ user.roles.join(","));
        if (notifier !is null)
            notifier.notifyUser(user.tenantId, user.username, NotificationMessage("Information", "security",
                "notification.welcome", [tenants.nameOf(user.tenantId)], "", ""));
        return user;
    }

    User update(const ref Principal actor, UserId id, Json payload) {
        requireScope(actor, Scope.Admin);
        auto user = load(actor, id);
        immutable previousRoles = user.roles.dup;
        FieldError[] errors;
        if ("displayName" in payload) user.displayName = str(payload, "displayName").strip;
        if ("email" in payload) user.email = str(payload, "email").strip;
        if ("language" in payload) user.language = str(payload, "language", "");
        if ("roles" in payload) {
            auto requested = parseRoles(actor, payload, errors);
            // Assignments of PlatformOperator the actor cannot grant stay as they are.
            if (!mayGrantPlatformRole(actor) && previousRoles.canFind("PlatformOperator")
                    && !requested.canFind("PlatformOperator"))
                requested ~= "PlatformOperator";
            user.roles = requested;
        }
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;
        if ("unlock" in payload && payload["unlock"].type == Json.Type.bool_ && payload["unlock"].get!bool) {
            user.lockedUntil = "";
            user.failedLogins = 0;
        }
        if (user.email.length && !AuthenticationUseCase.isPlausibleEmail(user.email))
            errors ~= FieldError("email", "validation.email");
        auto password = str(payload, "password");
        if (password.length) {
            errors ~= checkPassword(password, user.username, policy.minPasswordLength);
            user.passwordHash = hasher.hash(password);
            user.passwordChangedAt = clock.nowIso();
        }
        if (errors.length) throw new ValidationException(errors);
        if (user.id == actor.userId && (!user.active || !isAdmin(user)))
            throw new ConflictException("error.selfLockout");
        ensureAdminRemains(actor.tenantId, user);
        user.modifiedBy = actor.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(actor, "update", user.username, "roles=" ~ user.roles.join(",") ~ " active=" ~ user.active.to!string);
        if (notifier !is null && user.roles != previousRoles)
            notifier.notifyUser(user.tenantId, user.username, NotificationMessage("Information", "security",
                "notification.rolesChanged", [user.roles.join(", ")], "", ""), actor.username);
        return user;
    }

    void remove(const ref Principal actor, UserId id) {
        requireScope(actor, Scope.Admin);
        auto user = load(actor, id);
        if (user.id == actor.userId)
            throw new ConflictException("error.selfLockout");
        User removed = user;
        removed.active = false;
        ensureAdminRemains(actor.tenantId, removed);
        users.remove(id);
        record(actor, "delete", user.username, "");
    }

    AuditEvent[] auditTrail(const ref Principal actor, size_t max) {
        requireScope(actor, Scope.Admin);
        return audit is null ? null : audit.recent(actor.tenantId, max);
    }

    /// True if the roles of the user grant the Admin scope.
    bool isAdmin(const ref User user) {
        return resolver.scopesOfRoles(user.tenantId, user.roles).canFind(Scope.Admin);
    }

    /// lowercase letters, digits, '.', '_', '-', 3..64 characters.
    static bool isValidUsername(string name) pure nothrow {
        import std.ascii : isDigit, isLower;

        if (name.length < 3 || name.length > 64) return false;
        foreach (c; name)
            if (!(c.isLower || c.isDigit || c == '.' || c == '_' || c == '-' || c == '@'))
                return false;
        return true;
    }

    private bool mayGrantPlatformRole(const ref Principal actor) {
        return actor.has(Scope.TenantAdmin) && tenants.isProvider(actor.tenantId);
    }

    private User load(const ref Principal actor, UserId id) {
        User user;
        if (!users.tryFindById(id, user) || user.tenantId != actor.tenantId)
            throw new NotFoundException("users", id);
        return user;
    }

    /// At least one active user with the Admin scope must remain in the tenant.
    private void ensureAdminRemains(TenantId tenant, const ref User changed) {
        auto admins = users.findAll(tenant)
            .filter!(u => u.id != changed.id && u.active && isAdmin(u))
            .count;
        if (admins == 0 && !(changed.active && isAdmin(changed)))
            throw new ConflictException("error.lastAdmin");
    }

    private string[] parseRoles(const ref Principal actor, Json payload, ref FieldError[] errors) {
        string[] roles;
        auto p = "roles" in payload;
        if (p is null) return roles;
        string[] names;
        if (p.type == Json.Type.array) {
            foreach (r; (*p).byValue) if (r.type == Json.Type.string) names ~= r.get!string.strip;
        } else if (p.type == Json.Type.string) {
            foreach (r; p.get!string.split(",")) names ~= r.strip;
        }
        foreach (name; names) {
            if (!name.length || roles.canFind(name)) continue;
            if (!resolver.isKnown(actor.tenantId, name))
                errors ~= FieldError("roles", "validation.role", [name]);
            else if (name == "PlatformOperator" && !mayGrantPlatformRole(actor))
                errors ~= FieldError("roles", "validation.roleNotGrantable", [name]);
            else
                roles ~= name;
        }
        return roles;
    }

    private static string str(Json payload, string key, string fallback = "") {
        if (payload.type != Json.Type.object) return fallback;
        auto p = key in payload;
        return p !is null && p.type == Json.Type.string ? p.get!string : fallback;
    }

    private void record(const ref Principal actor, string action, string target, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), actor.tenantId, actor.username, "iam.user." ~ action, target, true, detail));
    }
}
