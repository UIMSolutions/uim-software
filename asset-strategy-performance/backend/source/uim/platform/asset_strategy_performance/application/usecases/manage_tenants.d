/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.manage_tenants;

import std.algorithm : canFind, count, sort;
import std.conv : to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.application.usecases.authentication : AuthPolicy, AuthenticationUseCase;
import uim.platform.asset_strategy_performance.application.usecases.manage_users : ManageUsersUseCase;
import uim.platform.asset_strategy_performance.application.usecases.notifications;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Tenant administration of the platform operator (scope TenantAdmin, only in the provider tenant): onboard a
/// tenant with its first administrator, change limits and retention, suspend and resume it, and offboard it
/// (deletes all its data). The provider tenant itself can neither be suspended nor deleted.
class ManageTenantsUseCase {
    private ITenantRepository tenants;
    private IUserRepository users;
    private IDocumentStore store;
    private string[] collections;
    private size_t delegate(TenantId) @safe[] purgeHooks;
    private TenantDirectory directory;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private AuthPolicy policy;
    private NotificationsUseCase notifier;

    /// `collections`: every collection holding tenant data (purged on deletion).
    this(ITenantRepository tenants, IUserRepository users, IDocumentStore store, string[] collections,
        TenantDirectory directory, IPasswordHasher hasher, IAuditLog audit, IClock clock, IIdGenerator ids,
        AuthPolicy policy, NotificationsUseCase notifier = null) {
        this.tenants = tenants;
        this.users = users;
        this.store = store;
        this.collections = collections;
        this.directory = directory;
        this.hasher = hasher;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
        this.policy = policy;
        this.notifier = notifier;
    }

    /// Registers a tenant if it is missing (bootstrap of the provider tenant and of XSUAA subscribers).
    Tenant ensure(TenantId id, string name) {
        Tenant t;
        if (tenants.tryFind(id, t))
            return t;
        t.id = id;
        t.name = name.length ? name : id;
        t.createdBy = systemActor;
        t.createdAt = clock.nowIso();
        t.modifiedBy = t.createdBy;
        t.modifiedAt = t.createdAt;
        tenants.save(t);
        return t;
    }

    /// The own tenant of the principal (shell header, settings), any authenticated user.
    Json current(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        Tenant t;
        if (!tenants.tryFind(actor.tenantId, t)) {
            t.id = actor.tenantId;
            t.name = actor.tenantId;
        }
        auto j = view(t);
        j["provider"] = directory.isProvider(t.id);
        return j;
    }

    Json list(const ref Principal actor) {
        requireOperator(actor);
        auto all = tenants.findAll();
        all.sort!((a, b) => a.id < b.id);
        auto arr = Json.emptyArray;
        foreach (ref t; all)
            arr ~= withStatistics(t);
        return arr;
    }

    Json get(const ref Principal actor, TenantId id) {
        requireOperator(actor);
        return withStatistics(load(id));
    }

    /// { id, name, description, contactEmail, maxUsers, retentionDays,
    ///   adminUsername, adminPassword, adminEmail, adminDisplayName }
    Json create(const ref Principal actor, Json payload) {
        requireOperator(actor);
        FieldError[] errors;
        Tenant t;
        t.id = str(payload, "id").strip.toLower;
        t.name = str(payload, "name").strip;
        t.description = str(payload, "description").strip;
        t.contactEmail = str(payload, "contactEmail").strip;
        t.maxUsers = num(payload, "maxUsers", 0);
        t.retentionDays = num(payload, "retentionDays", 365);
        if (!isValidTenantKey(t.id))
            errors ~= FieldError("id", "validation.tenantKey");
        else if (directory.exists(t.id) || t.id == directory.providerTenant)
            errors ~= FieldError("id", "validation.tenantTaken");
        if (!t.name.length) errors ~= FieldError("name", "validation.required");
        if (t.contactEmail.length && !AuthenticationUseCase.isPlausibleEmail(t.contactEmail))
            errors ~= FieldError("contactEmail", "validation.email");
        errors ~= checkLimits(t);

        auto adminName = str(payload, "adminUsername").strip.toLower;
        if (!adminName.length) adminName = "admin";
        auto adminPassword = str(payload, "adminPassword");
        auto adminEmail = str(payload, "adminEmail").strip;
        if (!ManageUsersUseCase.isValidUsername(adminName))
            errors ~= FieldError("adminUsername", "validation.username");
        foreach (e; checkPassword(adminPassword, adminName, policy.minPasswordLength))
            errors ~= FieldError("adminPassword", e.messageKey, e.args);
        if (adminEmail.length && !AuthenticationUseCase.isPlausibleEmail(adminEmail))
            errors ~= FieldError("adminEmail", "validation.email");
        if (errors.length) throw new ValidationException(errors);

        t.status = TenantStatus.active;
        t.createdBy = actor.username;
        t.createdAt = clock.nowIso();
        t.modifiedBy = t.createdBy;
        t.modifiedAt = t.createdAt;
        tenants.save(t);

        User admin;
        admin.id = ids.next("users");
        admin.tenantId = t.id;
        admin.username = adminName;
        admin.displayName = str(payload, "adminDisplayName").strip;
        if (!admin.displayName.length) admin.displayName = "Administrator";
        admin.email = adminEmail;
        admin.roles = ["Administrator"];
        admin.passwordHash = hasher.hash(adminPassword);
        admin.createdBy = actor.username;
        admin.createdAt = t.createdAt;
        admin.modifiedBy = admin.createdBy;
        admin.modifiedAt = admin.createdAt;
        admin.passwordChangedAt = admin.createdAt;
        users.save(admin);

        record(actor, "create", t.id, "admin=" ~ admin.username);
        if (notifier !is null)
            notifier.notifyUser(t.id, admin.username, NotificationMessage("Information", "security",
                "notification.welcome", [t.name], "", ""));
        return withStatistics(t);
    }

    /// Name, description, contact, limits, retention and status (active | suspended).
    Json update(const ref Principal actor, TenantId id, Json payload) {
        requireOperator(actor);
        auto t = load(id);
        FieldError[] errors;
        if ("name" in payload) t.name = str(payload, "name").strip;
        if ("description" in payload) t.description = str(payload, "description").strip;
        if ("contactEmail" in payload) t.contactEmail = str(payload, "contactEmail").strip;
        if ("maxUsers" in payload) t.maxUsers = num(payload, "maxUsers", t.maxUsers);
        if ("retentionDays" in payload) t.retentionDays = num(payload, "retentionDays", t.retentionDays);
        if ("status" in payload) {
            auto s = str(payload, "status");
            if (s == "active") t.status = TenantStatus.active;
            else if (s == "suspended") t.status = TenantStatus.suspended;
            else errors ~= FieldError("status", "validation.type");
        }
        if (!t.name.length) errors ~= FieldError("name", "validation.required");
        if (t.contactEmail.length && !AuthenticationUseCase.isPlausibleEmail(t.contactEmail))
            errors ~= FieldError("contactEmail", "validation.email");
        errors ~= checkLimits(t);
        if (errors.length) throw new ValidationException(errors);
        if (directory.isProvider(t.id) && t.status != TenantStatus.active)
            throw new ConflictException("error.providerTenant");
        t.modifiedBy = actor.username;
        t.modifiedAt = clock.nowIso();
        tenants.save(t);
        record(actor, "update", t.id, "status=" ~ t.status.to!string);
        return withStatistics(t);
    }

    /// Registers a cleanup of data outside the document store (e.g. file contents) that runs on offboarding
    /// and returns the number of removed items.
    void onPurge(size_t delegate(TenantId) @safe hook) {
        purgeHooks ~= hook;
    }

    /// Offboarding: only suspended tenants; purges every document of the tenant. Returns the number of
    /// removed documents.
    size_t remove(const ref Principal actor, TenantId id) {
        requireOperator(actor);
        auto t = load(id);
        if (directory.isProvider(t.id))
            throw new ConflictException("error.providerTenant");
        if (t.status != TenantStatus.suspended)
            throw new ConflictException("error.tenantNotSuspended", [t.id]);
        size_t removed;
        foreach (collection; collections)
            foreach (doc; store.list(collection, t.id)) {
                if (store.remove(collection, storageKey(doc)))
                    removed++;
            }
        size_t blobs;
        foreach (hook; purgeHooks) blobs += hook(t.id);
        tenants.remove(t.id);
        record(actor, "delete", t.id, "documents=" ~ removed.to!string ~ " files=" ~ blobs.to!string);
        return removed;
    }

    static Json view(const ref Tenant t) {
        auto j = Json.emptyObject;
        j["id"] = t.id;
        j["name"] = t.name;
        j["description"] = t.description;
        j["contactEmail"] = t.contactEmail;
        j["maxUsers"] = t.maxUsers;
        j["retentionDays"] = t.retentionDays;
        j["status"] = t.status.to!string;
        j["createdBy"] = t.createdBy;
        j["createdAt"] = t.createdAt;
        j["modifiedBy"] = t.modifiedBy;
        j["modifiedAt"] = t.modifiedAt;
        return j;
    }

    private Json withStatistics(const Tenant t) {
        auto j = view(t);
        j["provider"] = directory.isProvider(t.id);
        j["userCount"] = cast(long) users.findAll(t.id).length;
        long documents;
        foreach (c; collections) documents += store.list(c, t.id).length;
        j["documentCount"] = documents;
        return j;
    }

    private void requireOperator(const ref Principal actor) {
        requireScope(actor, Scope.TenantAdmin);
        if (!directory.isProvider(actor.tenantId))
            throw new AccessDeniedException(Scope.TenantAdmin.to!string);
    }

    private Tenant load(TenantId id) {
        Tenant t;
        if (!tenants.tryFind(id, t))
            throw new NotFoundException("tenants", id);
        return t;
    }

    private static FieldError[] checkLimits(const ref Tenant t) {
        FieldError[] errors;
        if (t.maxUsers < 0 || t.maxUsers > 100_000)
            errors ~= FieldError("maxUsers", "validation.range", ["0", "100000"]);
        if (t.retentionDays < 1 || t.retentionDays > 3650)
            errors ~= FieldError("retentionDays", "validation.range", ["1", "3650"]);
        return errors;
    }

    private static string str(Json payload, string key) {
        if (payload.type != Json.Type.object) return "";
        auto p = key in payload;
        return p !is null && p.type == Json.Type.string ? p.get!string : "";
    }

    private static long num(Json payload, string key, long fallback) @trusted {
        if (payload.type != Json.Type.object) return fallback;
        auto p = key in payload;
        if (p is null) return fallback;
        if (p.type == Json.Type.int_) return p.get!long;
        if (p.type == Json.Type.float_) return cast(long) p.get!double;
        if (p.type == Json.Type.string) {
            try return p.get!string.strip.to!long;
            catch (Exception) return -1;
        }
        return fallback;
    }

    private void record(const ref Principal actor, string action, string target, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), actor.tenantId, actor.username, "platform.tenant." ~ action, target, true, detail));
    }
}
