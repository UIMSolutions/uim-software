/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.usecases.manage_tenants;

import std.algorithm : canFind, count, sort;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json;
import uim.platform.eam.application.services;
import uim.platform.eam.application.usecases.authentication : AuthPolicy, AuthenticationUseCase;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// Tenant lifecycle of the multi-tenant service (scope Platform, provider tenant only):
/// onboarding (tenant + its first administrator), changes, suspension, offboarding (data purge) and the
/// subscription callbacks of the SAP BTP SaaS provisioning service.
class ManageTenantsUseCase {
    private ITenantRepository tenants;
    private IUserRepository users;
    private ITenantDataPurger purger;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IIdGenerator ids;
    private AuthPolicy auth;
    private TenancyPolicy policy;

    this(ITenantRepository tenants, IUserRepository users, ITenantDataPurger purger, IPasswordHasher hasher,
        IAuditLog audit, IClock clock, IIdGenerator ids, AuthPolicy auth, TenancyPolicy policy) {
        this.tenants = tenants;
        this.users = users;
        this.purger = purger;
        this.hasher = hasher;
        this.audit = audit;
        this.clock = clock;
        this.ids = ids;
        this.auth = auth;
        this.policy = policy;
    }

    const(TenancyPolicy) settings() const {
        return policy;
    }

    /// Registers the provider tenant at startup (idempotent).
    void bootstrap(string name) {
        Tenant t;
        if (tenants.tryFind(policy.providerTenant, t)) return;
        t.id = policy.providerTenant;
        t.name = name;
        t.subdomain = policy.providerTenant;
        t.source = "bootstrap";
        t.createdBy = "system";
        t.createdAt = clock.nowIso();
        t.modifiedBy = t.createdBy;
        t.modifiedAt = t.createdAt;
        tenants.save(t);
    }

    bool isActive(TenantId id) {
        return isTenantActive(tenants, id);
    }

    /// Name of a tenant for the shell header ("" when unknown).
    string nameOf(TenantId id) {
        Tenant t;
        return tenants.tryFind(id, t) ? t.name : "";
    }

    Tenant[] list(const ref Principal actor) {
        requirePlatform(actor, policy);
        auto result = tenants.findAll();
        result.sort!((a, b) => a.id < b.id);
        return result;
    }

    Tenant get(const ref Principal actor, TenantId id) {
        requirePlatform(actor, policy);
        return load(id);
    }

    /// Number of users of a tenant (tenant list).
    size_t userCount(TenantId id) {
        return users.findAll(id).length;
    }

    /// Onboards a tenant: { id, name, subdomain?, contactEmail?, adminUsername, adminPassword, adminEmail? }.
    /// The first administrator signs in with the tenant key and manages the tenant's users.
    Tenant create(const ref Principal actor, Json payload) {
        requirePlatform(actor, policy);
        FieldError[] errors;
        Tenant t;
        t.id = str(payload, "id").strip.toLower;
        t.name = str(payload, "name").strip;
        t.subdomain = str(payload, "subdomain").strip.toLower;
        t.contactEmail = str(payload, "contactEmail").strip;
        if (!isValidTenantKey(t.id))
            errors ~= FieldError("id", "validation.tenantKey");
        if (!t.name.length)
            errors ~= FieldError("name", "validation.required");
        if (t.contactEmail.length && !AuthenticationUseCase.isPlausibleEmail(t.contactEmail))
            errors ~= FieldError("contactEmail", "validation.email");
        Tenant existing;
        if (t.id.length && tenants.tryFind(t.id, existing))
            errors ~= FieldError("id", "validation.tenantTaken");

        auto adminName = str(payload, "adminUsername", "admin").strip.toLower;
        auto adminPassword = str(payload, "adminPassword");
        if (adminName.length < 3)
            errors ~= FieldError("adminUsername", "validation.username");
        foreach (e; checkPassword(adminPassword, adminName, auth.minPasswordLength))
            errors ~= FieldError("adminPassword", e.messageKey, e.args);
        if (errors.length) throw new ValidationException(errors);

        if (!t.subdomain.length) t.subdomain = t.id;
        t.source = "manual";
        t.createdBy = actor.username;
        t.createdAt = clock.nowIso();
        t.modifiedBy = t.createdBy;
        t.modifiedAt = t.createdAt;
        tenants.save(t);

        User admin;
        admin.id = ids.next("users");
        admin.tenantId = t.id;
        admin.username = adminName;
        admin.displayName = "Administrator";
        admin.email = str(payload, "adminEmail").strip;
        admin.roles = ["Administrator"];
        admin.passwordHash = hasher.hash(adminPassword);
        admin.createdBy = actor.username;
        admin.createdAt = t.createdAt;
        admin.modifiedBy = admin.createdBy;
        admin.modifiedAt = admin.createdAt;
        admin.passwordChangedAt = admin.createdAt;
        users.save(admin);
        record(actor, "create", t.id, "admin=" ~ adminName);
        logInfo("tenant %s onboarded by %s", t.id, actor.username);
        return t;
    }

    /// Changes name, subdomain, contact or status (active | suspended) of a tenant.
    Tenant update(const ref Principal actor, TenantId id, Json payload) {
        requirePlatform(actor, policy);
        auto t = load(id);
        FieldError[] errors;
        if ("name" in payload) t.name = str(payload, "name").strip;
        if ("subdomain" in payload) t.subdomain = str(payload, "subdomain").strip.toLower;
        if ("contactEmail" in payload) t.contactEmail = str(payload, "contactEmail").strip;
        if (!t.name.length) errors ~= FieldError("name", "validation.required");
        if (t.contactEmail.length && !AuthenticationUseCase.isPlausibleEmail(t.contactEmail))
            errors ~= FieldError("contactEmail", "validation.email");
        if (auto s = "status" in payload) {
            try {
                t.status = s.get!string.to!TenantStatus;
            } catch (Exception) {
                errors ~= FieldError("status", "validation.type");
            }
        }
        if (errors.length) throw new ValidationException(errors);
        if (t.id == policy.providerTenant && t.status != TenantStatus.active)
            throw new ConflictException("error.providerTenant", [t.id]);
        t.modifiedBy = actor.username;
        t.modifiedAt = clock.nowIso();
        tenants.save(t);
        record(actor, "update", t.id, "status=" ~ t.status.to!string);
        return t;
    }

    /// Offboards a suspended tenant: removes all its business objects and users, then the tenant.
    size_t remove(const ref Principal actor, TenantId id) {
        requirePlatform(actor, policy);
        auto t = load(id);
        if (t.id == policy.providerTenant)
            throw new ConflictException("error.providerTenant", [t.id]);
        if (t.status != TenantStatus.suspended)
            throw new ConflictException("error.tenantNotSuspended", [t.id]);
        immutable removed = purger.purge(t.id);
        tenants.remove(t.id);
        record(actor, "delete", t.id, "purged=" ~ removed.to!string);
        logWarn("tenant %s offboarded by %s: %s documents removed", t.id, actor.username, removed);
        return removed;
    }

    /// SaaS provisioning: subscription of a consumer subaccount (PUT /callback/v1.0/tenants/:id). Idempotent;
    /// a suspended tenant is reactivated. Identities come from the consumer's XSUAA, so no user is created.
    Tenant subscribe(const ref Principal actor, TenantId id, string subdomain, string name) {
        requirePlatform(actor, policy);
        Tenant t;
        immutable known = tenants.tryFind(id, t);
        if (!known) {
            if (!id.length || id.length > 64)
                throw new ValidationException([FieldError("id", "validation.tenantKey")]);
            t.id = id;
            t.source = "subscription";
            t.createdBy = actor.username;
            t.createdAt = clock.nowIso();
        }
        if (subdomain.length) t.subdomain = subdomain.toLower;
        if (name.length) t.name = name;
        if (!t.name.length) t.name = t.subdomain.length ? t.subdomain : t.id;
        t.status = TenantStatus.active;
        t.modifiedBy = actor.username;
        t.modifiedAt = clock.nowIso();
        tenants.save(t);
        record(actor, known ? "resubscribe" : "subscribe", t.id, "subdomain=" ~ t.subdomain);
        return t;
    }

    /// SaaS provisioning: unsubscription (DELETE /callback/v1.0/tenants/:id) removes the tenant and its data.
    void unsubscribe(const ref Principal actor, TenantId id) {
        requirePlatform(actor, policy);
        if (id == policy.providerTenant)
            throw new ConflictException("error.providerTenant", [id]);
        immutable removed = purger.purge(id);
        tenants.remove(id);
        record(actor, "unsubscribe", id, "purged=" ~ removed.to!string);
    }

    private Tenant load(TenantId id) {
        Tenant t;
        if (!tenants.tryFind(id, t))
            throw new NotFoundException("tenants", id);
        return t;
    }

    private static string str(Json payload, string key, string fallback = "") @trusted {
        if (payload.type != Json.Type.object) return fallback;
        auto p = key in payload;
        return p !is null && p.type == Json.Type.string ? p.get!string : fallback;
    }

    private void record(const ref Principal actor, string action, string target, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), policy.providerTenant, actor.username, "platform.tenant." ~ action,
                target, true, detail));
    }
}
