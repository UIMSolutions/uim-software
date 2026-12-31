/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.usecases.manage_users;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import uim.platform.eam.application.dtos;
import uim.platform.eam.application.services;
import uim.platform.eam.application.usecases.authentication : AuthPolicy;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// Identity & access management: administration of users and role assignments (scope Admin).
class ManageUsersUseCase {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private AuthPolicy policy;
    private TenancyPolicy tenancy;

    this(IUserRepository users, IPasswordHasher hasher, IAuditLog audit, IClock clock, IIdGenerator ids, AuthPolicy policy,
        TenancyPolicy tenancy = TenancyPolicy.init) {
        this.users = users;
        this.tenancy = tenancy;
        this.hasher = hasher;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
        this.policy = policy;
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

    User create(const ref Principal actor, Json payload) {
        requireScope(actor, Scope.Admin);
        FieldError[] errors;
        User user;
        user.username = str(payload, "username").strip.toLower;
        user.displayName = str(payload, "displayName").strip;
        user.email = str(payload, "email").strip;
        user.language = str(payload, "language", "");
        user.roles = parseRoles(payload, errors);
        checkRoleGrant(actor, null, user.roles, errors);
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;

        checkContact(user, errors);
        if (!isValidUsername(user.username))
            errors ~= FieldError("username", "validation.username");
        User existing;
        if (user.username.length && users.tryFindByUsername(actor.tenantId, user.username, existing))
            errors ~= FieldError("username", "validation.usernameTaken");
        auto password = str(payload, "password");
        errors ~= checkPassword(password, user.username, policy.minPasswordLength);
        if (errors.length) throw new ValidationException(errors);

        user.id = ids.next("users");
        user.tenantId = actor.tenantId;
        user.passwordHash = hasher.hash(password);
        user.createdBy = actor.username;
        user.createdAt = clock.nowIso();
        user.modifiedBy = user.createdBy;
        user.modifiedAt = user.createdAt;
        user.passwordChangedAt = user.createdAt;
        users.save(user);
        record(actor, "create", user.username, "roles=" ~ user.roles.to!string);
        return user;
    }

    User update(const ref Principal actor, UserId id, Json payload) {
        requireScope(actor, Scope.Admin);
        auto user = load(actor, id);
        guardPlatformAccount(actor, user);
        FieldError[] errors;
        if ("displayName" in payload) user.displayName = str(payload, "displayName").strip;
        if ("email" in payload) user.email = str(payload, "email").strip;
        if ("language" in payload) user.language = str(payload, "language", "");
        if ("roles" in payload) {
            auto previous = user.roles.dup;
            user.roles = parseRoles(payload, errors);
            checkRoleGrant(actor, previous, user.roles, errors);
        }
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;
        if ("unlock" in payload && payload["unlock"].type == Json.Type.bool_ && payload["unlock"].get!bool) {
            user.lockedUntil = "";
            user.failedLogins = 0;
        }
        checkContact(user, errors);
        auto password = str(payload, "password");
        if (password.length)
            errors ~= checkPassword(password, user.username, policy.minPasswordLength);
        if (errors.length) throw new ValidationException(errors);
        if (password.length) {   // hashed only for valid input; signs the user out everywhere
            user.passwordHash = hasher.hash(password);
            user.passwordChangedAt = clock.nowIso();
            user.sessionVersion++;
        }

        if (user.id == actor.userId && (!user.active || !isAdmin(user)))
            throw new ConflictException("error.selfLockout");
        ensureAdminRemains(actor.tenantId, user);

        user.modifiedBy = actor.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(actor, "update", user.username, "roles=" ~ user.roles.to!string ~ " active=" ~ user.active.to!string);
        return user;
    }

    void remove(const ref Principal actor, UserId id) {
        requireScope(actor, Scope.Admin);
        auto user = load(actor, id);
        guardPlatformAccount(actor, user);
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
        return audit is null ? null : audit.recent(actor.tenantId, max, actor.tenantId == tenancy.providerTenant
            && actor.has(Scope.Platform));
    }

    /// Role catalog with the scopes each role grants; provider-only roles are listed in the provider tenant only.
    Json roleCatalog(const ref Principal actor) {
        requireScope(actor, Scope.Admin);
        return roleCatalog(actor.tenantId == tenancy.providerTenant);
    }

    static Json roleCatalog(bool provider = true) {
        import std.traits : EnumMembers;
        auto arr = Json.emptyArray;
        static foreach (r; EnumMembers!Role) {{
            if (provider || !isProviderRole(r)) {
                auto j = Json.emptyObject;
                j["name"] = r.to!string;
                auto scopes = Json.emptyArray;
                foreach (s; scopesOf(r)) scopes ~= Json(s.to!string);
                j["scopes"] = scopes;
                arr ~= j;
            }
        }}
        return arr;
    }

    private static void checkContact(const ref User user, ref FieldError[] errors) {
        if (user.email.length && !isPlausibleEmail(user.email))
            errors ~= FieldError("email", "validation.email");
        if (user.language.length && !isSupportedLanguage(user.language))
            errors ~= FieldError("language", "validation.type");
    }

    private User load(const ref Principal actor, UserId id) {
        User user;
        if (!users.tryFindById(id, user) || user.tenantId != actor.tenantId)
            throw new NotFoundException("users", id);
        return user;
    }

    /// At least one active administrator must remain in the tenant.
    private void ensureAdminRemains(TenantId tenant, const ref User changed) {
        auto admins = users.findAll(tenant)
            .filter!(u => u.id != changed.id && u.active && isAdmin(u))
            .count;
        if (admins == 0 && !(changed.active && isAdmin(changed)))
            throw new ConflictException("error.lastAdmin");
    }

    /// Administrators of a tenant: Administrator or PlatformAdministrator.
    private static bool isAdmin(const ref User u) {
        return u.roles.canFind("Administrator") || u.roles.canFind("PlatformAdministrator");
    }

    /// Accounts of platform administrators are changed (password, roles, deletion) by platform administrators only,
    /// so a tenant administrator of the provider tenant cannot take one over.
    private static void guardPlatformAccount(const ref Principal actor, const ref User target) {
        if (target.roles.canFind(Role.PlatformAdministrator.to!string) && !actor.has(Scope.Platform))
            throw new AccessDeniedException(Scope.Platform.to!string);
    }

    /// Provider-only roles exist in the provider tenant only and are granted or revoked by platform administrators.
    private void checkRoleGrant(const ref Principal actor, const(string)[] before, const(string)[] after, ref FieldError[] errors) {
        foreach (r; [Role.PlatformAdministrator]) {
            immutable name = r.to!string;
            immutable had = before.canFind(name), has = after.canFind(name);
            if (has && actor.tenantId != tenancy.providerTenant) {
                errors ~= FieldError("roles", "validation.roleNotAllowed", [name]);
                continue;
            }
            if (had != has && !actor.has(Scope.Platform))
                throw new AccessDeniedException(Scope.Platform.to!string);
        }
    }

    private static string[] parseRoles(Json payload, ref FieldError[] errors) {
        string[] roles;
        auto p = "roles" in payload;
        if (p is null) return roles;
        string[] names;
        if (p.type == Json.Type.array) {
            foreach (r; (*p).byValue) if (r.type == Json.Type.string) names ~= r.get!string;
        } else if (p.type == Json.Type.string) {
            import std.array : split;
            foreach (r; p.get!string.split(",")) names ~= r.strip;
        }
        foreach (name; names) {
            if (!name.length) continue;
            try {
                auto role = name.to!Role.to!string;
                if (!roles.canFind(role)) roles ~= role;
            } catch (ConvException) {
                errors ~= FieldError("roles", "validation.role", [name]);
            }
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
