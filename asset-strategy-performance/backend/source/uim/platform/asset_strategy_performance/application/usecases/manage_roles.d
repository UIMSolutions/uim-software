/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.manage_roles;

import std.algorithm : canFind, count, filter, sort;
import std.array : array, join, split;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Role management of a tenant (scope Admin): the built-in role templates (read only) and custom roles, i.e.
/// named sets of scopes. Display is always part of a custom role; TenantAdmin is never grantable.
class ManageRolesUseCase {
    private IRoleRepository roles;
    private IUserRepository users;
    private RoleResolver resolver;
    private TenantDirectory tenants;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;

    this(IRoleRepository roles, IUserRepository users, RoleResolver resolver, TenantDirectory tenants,
        IAuditLog audit, IClock clock, IIdGenerator ids) {
        this.roles = roles;
        this.users = users;
        this.resolver = resolver;
        this.tenants = tenants;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
    }

    /// Built-in and custom roles with their scopes and the number of users holding them. Display suffices,
    /// so the role names can be shown everywhere; the admin views add the details.
    Json list(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        auto tenantUsers = users.findAll(actor.tenantId);
        long holders(string name) {
            return cast(long) tenantUsers.count!(u => u.roles.canFind(name));
        }

        auto arr = Json.emptyArray;
        static foreach (r; EnumMembers!Role) {{
            if (r != Role.PlatformOperator || tenants.isProvider(actor.tenantId)) {
                auto j = Json.emptyObject;
                j["id"] = r.to!string;
                j["name"] = r.to!string;
                j["description"] = "";
                j["builtIn"] = true;
                j["scopes"] = scopeArray(scopesOf(r));
                j["userCount"] = holders(r.to!string);
                arr ~= j;
            }
        }}
        auto custom = roles.findAll(actor.tenantId);
        custom.sort!((a, b) => a.name < b.name);
        foreach (ref role; custom) {
            auto j = view(role);
            j["userCount"] = holders(role.name);
            arr ~= j;
        }
        return arr;
    }

    /// Scope catalog for the role editor: name and whether a tenant may grant it.
    static Json scopeCatalog() {
        auto arr = Json.emptyArray;
        static foreach (s; EnumMembers!Scope) {{
            auto j = Json.emptyObject;
            j["name"] = s.to!string;
            j["grantable"] = grantableByTenant(s);
            arr ~= j;
        }}
        return arr;
    }

    RoleDefinition get(const ref Principal actor, RoleId id) {
        requireScope(actor, Scope.Admin);
        return load(actor, id);
    }

    RoleDefinition create(const ref Principal actor, Json payload) {
        requireScope(actor, Scope.Admin);
        FieldError[] errors;
        RoleDefinition role;
        role.name = str(payload, "name").strip;
        role.description = str(payload, "description").strip;
        role.scopes = parseScopes(payload, errors);
        if (!isValidRoleName(role.name))
            errors ~= FieldError("name", "validation.roleName");
        else if (isBuiltInRole(role.name) || nameTaken(actor.tenantId, role.name))
            errors ~= FieldError("name", "validation.roleNameTaken");
        if (errors.length) throw new ValidationException(errors);
        role.id = ids.next("roles");
        role.tenantId = actor.tenantId;
        role.createdBy = actor.username;
        role.createdAt = clock.nowIso();
        role.modifiedBy = role.createdBy;
        role.modifiedAt = role.createdAt;
        roles.save(role);
        record(actor, "create", role.name, "scopes=" ~ role.scopes.join(","));
        return role;
    }

    /// Description and scopes change; the name is the key of the assignments and stays.
    RoleDefinition update(const ref Principal actor, RoleId id, Json payload) {
        requireScope(actor, Scope.Admin);
        auto role = load(actor, id);
        FieldError[] errors;
        if ("name" in payload && str(payload, "name").strip != role.name)
            errors ~= FieldError("name", "validation.roleNameImmutable");
        if ("description" in payload) role.description = str(payload, "description").strip;
        if ("scopes" in payload) role.scopes = parseScopes(payload, errors);
        if (errors.length) throw new ValidationException(errors);
        auto previous = load(actor, id);
        role.modifiedBy = actor.username;
        role.modifiedAt = clock.nowIso();
        roles.save(role);
        // Taking Admin away from a role must leave an administrator in the tenant.
        if (!adminRemains(actor.tenantId)) {
            roles.save(previous);
            throw new ConflictException("error.lastAdmin");
        }
        record(actor, "update", role.name, "scopes=" ~ role.scopes.join(","));
        return role;
    }

    /// Roles still assigned to users cannot be deleted.
    void remove(const ref Principal actor, RoleId id) {
        requireScope(actor, Scope.Admin);
        auto role = load(actor, id);
        auto holders = users.findAll(actor.tenantId).count!(u => u.roles.canFind(role.name));
        if (holders > 0)
            throw new ConflictException("error.roleInUse", [role.name, holders.to!string]);
        roles.remove(actor.tenantId, id);
        record(actor, "delete", role.name, "");
    }

    static Json view(const ref RoleDefinition role) {
        auto j = Json.emptyObject;
        j["id"] = role.id;
        j["name"] = role.name;
        j["description"] = role.description;
        j["builtIn"] = false;
        auto scopes = Json.emptyArray;
        foreach (s; role.scopes) scopes ~= Json(s);
        j["scopes"] = scopes;
        j["createdBy"] = role.createdBy;
        j["createdAt"] = role.createdAt;
        j["modifiedBy"] = role.modifiedBy;
        j["modifiedAt"] = role.modifiedAt;
        return j;
    }

    private bool nameTaken(TenantId tenant, string name) {
        auto wanted = name.toLower;
        foreach (r; roles.findAll(tenant))
            if (r.name.toLower == wanted) return true;
        static foreach (r; EnumMembers!Role)
            if (r.to!string.toLower == wanted) return true;
        return false;
    }

    private bool adminRemains(TenantId tenant) {
        foreach (u; users.findAll(tenant))
            if (u.active && resolver.scopesOfRoles(tenant, u.roles).canFind(Scope.Admin))
                return true;
        return false;
    }

    /// Custom roles only: built-in roles are part of the authorization model and read only.
    private RoleDefinition load(const ref Principal actor, RoleId id) {
        if (isBuiltInRole(id))
            throw new ConflictException("error.roleBuiltIn", [id]);
        RoleDefinition role;
        if (!roles.tryFind(actor.tenantId, id, role))
            throw new NotFoundException("roles", id);
        return role;
    }

    /// Scope names from an array or a comma separated string; Display is always included.
    private static string[] parseScopes(Json payload, ref FieldError[] errors) {
        string[] names;
        auto p = "scopes" in payload;
        if (p !is null && p.type == Json.Type.array) {
            foreach (s; (*p).byValue) if (s.type == Json.Type.string) names ~= s.get!string.strip;
        } else if (p !is null && p.type == Json.Type.string) {
            foreach (s; p.get!string.split(",")) names ~= s.strip;
        }
        string[] result = ["Display"];
        foreach (name; names) {
            if (!name.length) continue;
            try {
                auto s = name.to!Scope;
                if (!grantableByTenant(s))
                    errors ~= FieldError("scopes", "validation.scopeNotGrantable", [name]);
                else if (!result.canFind(name))
                    result ~= name;
            } catch (ConvException) {
                errors ~= FieldError("scopes", "validation.scope", [name]);
            }
        }
        if (result.length == 1 && names.length == 0)
            errors ~= FieldError("scopes", "validation.required");
        return result;
    }

    private static Json scopeArray(Scope[] scopes) {
        auto arr = Json.emptyArray;
        foreach (s; scopes) arr ~= Json(s.to!string);
        return arr;
    }

    private static string str(Json payload, string key) {
        if (payload.type != Json.Type.object) return "";
        auto p = key in payload;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }

    private void record(const ref Principal actor, string action, string target, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), actor.tenantId, actor.username, "iam.role." ~ action, target, true, detail));
    }
}
