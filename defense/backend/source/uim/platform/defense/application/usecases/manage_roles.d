/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.usecases.manage_roles;

import std.algorithm : canFind, count;
import std.conv : to;
import std.string : strip;
import vibe.data.json : Json;
import uim.platform.defense.application.dtos;
import uim.platform.defense.application.services;
import uim.platform.defense.domain;
import uim.platform.defense.ports;

@safe:

/// Role and right management (scope Admin): custom roles next to the fixed built-in ones.
/// A change applies to the next request of every user who has the role.
class ManageRolesUseCase : IManageRoles {
    private IRoleRepository roles;
    private IUserRepository users;
    private RoleCatalog catalog;
    private IAuditLog audit;
    private IClock clock;

    this(IRoleRepository roles, IUserRepository users, RoleCatalog catalog, IAuditLog audit, IClock clock) {
        this.roles = roles;
        this.users = users;
        this.catalog = catalog;
        this.audit = audit;
        this.clock = clock;
    }

    RoleDefinition[] list(const ref Principal actor) {
        requireScope(actor, Scope.Admin);
        return catalog.all(actor.tenantId);
    }

    RoleDefinition get(const ref Principal actor, string name) {
        requireScope(actor, Scope.Admin);
        RoleDefinition role;
        if (!catalog.tryFind(actor.tenantId, name, role))
            throw new NotFoundException("roles", name);
        return role;
    }

    size_t[string] assignments(const ref Principal actor) {
        requireScope(actor, Scope.Admin);
        size_t[string] result;
        foreach (u; users.findAll(actor.tenantId))
            foreach (name; u.roles) result[name]++;
        return result;
    }

    RoleDefinition create(const ref Principal actor, Json payload) {
        requireScope(actor, Scope.Admin);
        RoleDefinition role;
        FieldError[] errors;
        role.name = textOf(payload, "name").strip;
        role.tenantId = actor.tenantId;
        RoleDefinition existing;
        if (!isRoleName(role.name))
            errors ~= FieldError("name", "validation.roleName");
        else if (isBuiltInRole(role.name) || roles.tryFind(actor.tenantId, role.name, existing))
            errors ~= FieldError("name", "validation.roleNameTaken");
        apply(role, payload, errors);
        if (errors.length) throw new ValidationException(errors);

        role.id = RoleDefinition.idOf(role.tenantId, role.name);
        role.createdBy = actor.username;
        role.createdAt = clock.nowIso();
        role.modifiedBy = role.createdBy;
        role.modifiedAt = role.createdAt;
        roles.save(role);
        record(actor, "create", role);
        return role;
    }

    RoleDefinition update(const ref Principal actor, string name, Json payload) {
        requireScope(actor, Scope.Admin);
        auto role = loadCustom(actor, name);
        FieldError[] errors;
        apply(role, payload, errors);
        if (errors.length) throw new ValidationException(errors);
        if (!role.scopes.canFind(Scope.Admin.to!string))
            ensureAdministratorsRemain(actor, role.name);
        role.modifiedBy = actor.username;
        role.modifiedAt = clock.nowIso();
        roles.save(role);
        record(actor, "update", role);
        return role;
    }

    void remove(const ref Principal actor, string name) {
        requireScope(actor, Scope.Admin);
        auto role = loadCustom(actor, name);
        immutable assigned = users.findAll(actor.tenantId).count!(u => u.roles.canFind(role.name));
        if (assigned)
            throw new ConflictException("error.roleInUse", [role.name, assigned.to!string]);
        roles.remove(actor.tenantId, role.name);
        record(actor, "delete", role);
    }

    private RoleDefinition loadCustom(const ref Principal actor, string name) {
        auto role = get(actor, name);
        if (isBuiltInRole(role.name))
            throw new ConflictException("error.builtInRole", [role.name]);
        return role;
    }

    private static void apply(ref RoleDefinition role, Json payload, ref FieldError[] errors) {
        if (payload.type != Json.Type.object) return;
        if ("description" in payload) role.description = textOf(payload, "description").strip;
        if ("scopes" in payload || !role.scopes.length) {
            string[] unknown;
            auto parsed = parseScopes(listOf(payload, "scopes"), unknown);
            foreach (u; unknown) errors ~= FieldError("scopes", "validation.scope", [u]);
            role.scopes = null;
            foreach (s; parsed) role.scopes ~= s.to!string;
        }
    }

    /// The role `weakened` is about to lose the Admin right: without it, the actor and at least
    /// one active user must still be administrators.
    private void ensureAdministratorsRemain(const ref Principal actor, string weakened) {
        size_t administrators;
        foreach (u; users.findAll(actor.tenantId)) {
            string[] others;
            foreach (r; u.roles) if (r != weakened) others ~= r;
            u.roles = others;
            immutable admin = catalog.isAdministrator(u);
            if (admin) administrators++;
            else if (u.id == actor.userId) throw new ConflictException("error.selfLockout");
        }
        if (!administrators) throw new ConflictException("error.lastAdmin");
    }

    private void record(const ref Principal actor, string action, const ref RoleDefinition role) {
        audit.record(AuditEvent(clock.nowIso(), actor.tenantId, actor.username, "iam.role." ~ action, role.name,
            true, "scopes=" ~ role.scopes.to!string));
    }
}
