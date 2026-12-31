/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.usecases.manage_users;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import uim.platform.defense.application.dtos;
import uim.platform.defense.application.services;
import uim.platform.defense.application.usecases.authentication : AuthPolicy;
import uim.platform.defense.domain;
import uim.platform.defense.ports;

@safe:

/// Identity & access management: administration of users and role assignments (scope Admin).
class ManageUsersUseCase {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private AuthPolicy policy;

    this(IUserRepository users, IPasswordHasher hasher, IAuditLog audit, IClock clock, IIdGenerator ids, AuthPolicy policy) {
        this.users = users;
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
        user.language = str(payload, "language", "en");
        user.mustChangePassword = flag(payload, "mustChangePassword", true);
        user.roles = parseRoles(payload, errors);
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;

        if (user.username.length < 3)
            errors ~= FieldError("username", "validation.username");
        else if (!isUsername(user.username))
            errors ~= FieldError("username", "validation.usernameFormat");
        errors ~= checkProfile(user);
        User existing;
        if (user.username.length && users.tryFindByUsername(user.username, existing))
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
        FieldError[] errors;
        if ("displayName" in payload) user.displayName = str(payload, "displayName").strip;
        if ("email" in payload) user.email = str(payload, "email").strip;
        if ("language" in payload) user.language = str(payload, "language", "en");
        if ("roles" in payload) user.roles = parseRoles(payload, errors);
        if ("active" in payload && payload["active"].type == Json.Type.bool_)
            user.active = payload["active"].get!bool;
        if ("mustChangePassword" in payload)
            user.mustChangePassword = flag(payload, "mustChangePassword", user.mustChangePassword);
        errors ~= checkProfile(user);
        if (flag(payload, "unlock", false)) {
            user.lockedUntil = "";
            user.failedLogins = 0;
        }
        auto password = str(payload, "password");
        if (password.length) {
            errors ~= checkPassword(password, user.username, policy.minPasswordLength);
        }
        if (errors.length) throw new ValidationException(errors);
        if (password.length) {
            user.passwordHash = hasher.hash(password);
            user.passwordChangedAt = clock.nowIso();
            user.mustChangePassword = flag(payload, "mustChangePassword", true);
        }
        // A new password, deactivation or an explicit request ends all sessions of the user.
        immutable endSessions = password.length || !user.active || flag(payload, "endSessions", false);
        if (endSessions) user.sessionEpoch++;

        if (user.id == actor.userId && (!user.active || !user.roles.canFind("Administrator")))
            throw new ConflictException("error.selfLockout");
        ensureAdminRemains(actor.tenantId, user);

        user.modifiedBy = actor.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(actor, "update", user.username, "roles=" ~ user.roles.to!string ~ " active=" ~ user.active.to!string
            ~ (password.length ? " password reset" : "") ~ (endSessions ? " sessions ended" : ""));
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

    /// Role catalog with the scopes each role grants.
    static Json roleCatalog() {
        import std.traits : EnumMembers;
        auto arr = Json.emptyArray;
        static foreach (r; EnumMembers!Role) {{
            auto j = Json.emptyObject;
            j["name"] = r.to!string;
            auto scopes = Json.emptyArray;
            foreach (s; scopesOf(r)) scopes ~= Json(s.to!string);
            j["scopes"] = scopes;
            arr ~= j;
        }}
        return arr;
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
            .filter!(u => u.id != changed.id && u.active && u.roles.canFind("Administrator"))
            .count;
        if (admins == 0 && !(changed.active && changed.roles.canFind("Administrator")))
            throw new ConflictException("error.lastAdmin");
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

    /// Letters a-z, digits and . _ - @ (the name is already lower-case).
    private static bool isUsername(string name) pure {
        import std.algorithm.searching : all;
        import std.ascii : isDigit, isLower;
        import std.utf : byCodeUnit;
        return name.length <= 64 && name.byCodeUnit.all!(ch => isLower(ch) || isDigit(ch) || ch == '.' || ch == '_' || ch == '-' || ch == '@');
    }

    private static FieldError[] checkProfile(const ref User user) {
        FieldError[] errors;
        if (user.email.length && !isEmail(user.email))
            errors ~= FieldError("email", "validation.email");
        if (!isSupportedLanguage(user.language))
            errors ~= FieldError("language", "validation.language", [user.language]);
        return errors;
    }

    /// Plausibility check only: one @, a non-empty local part, a dot inside the domain and no white space.
    private static bool isEmail(string email) pure {
        import std.string : indexOf, indexOfAny, lastIndexOf;
        immutable at = email.indexOf('@');
        if (email.length > 254 || at < 1 || at != email.lastIndexOf('@') || email.indexOfAny(" \t\r\n<>,;") >= 0) return false;
        auto domain = email[at + 1 .. $];
        immutable dot = domain.lastIndexOf('.');
        return dot > 0 && dot + 1 < domain.length;
    }

    private static bool flag(Json payload, string key, bool fallback) {
        if (payload.type != Json.Type.object) return fallback;
        auto p = key in payload;
        return p !is null && p.type == Json.Type.bool_ ? p.get!bool : fallback;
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
