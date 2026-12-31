/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.usecases.authentication;

import std.conv : ConvException, to;
import std.string : strip, toLower;
import uim.platform.eam.application.services;
import uim.platform.eam.domain;
import uim.platform.eam.ports;

@safe:

/// Lockout and password rules of the local IAM.
struct AuthPolicy {
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    size_t minPasswordLength = 10;
}

struct LoginResult {
    IssuedToken token;
    User user;
    Principal principal;
}

/// Login, token refresh, logout and password change (local IAM with JWT). Tenant aware: usernames are unique
/// per tenant, suspended tenants cannot sign in, provider-only roles take no effect outside the provider tenant.
class AuthenticationUseCase {
    private IUserRepository users;
    private ITenantRepository tenants;
    private TenancyPolicy tenancy;
    private IPasswordHasher hasher;
    private ITokenService tokens;
    private IAuditLog audit;
    private IClock clock;
    private AuthPolicy policy;
    private string dummyHash;
    private IRateLimiter attempts;

    this(IUserRepository users, IPasswordHasher hasher, ITokenService tokens, IAuditLog audit, IClock clock,
        AuthPolicy policy, ITenantRepository tenants = null, TenancyPolicy tenancy = TenancyPolicy.init,
        IRateLimiter attempts = null) {
        this.users = users;
        this.tenants = tenants;
        this.tenancy = tenancy;
        this.hasher = hasher;
        this.tokens = tokens;
        this.audit = audit;
        this.clock = clock;
        this.policy = policy;
        this.attempts = attempts;
    }

    /// Signs a user in. `tenant` selects the tenant; without it the username must be unique across tenants.
    /// Failed attempts are limited per `clientAddress` (all user names together) in addition to the account lockout.
    LoginResult login(string username, string password, string tenant = "", string clientAddress = "") {
        if (!tokens.canIssue)
            throw new AuthenticationException("error.localLoginDisabled");
        immutable attemptKey = clientAddress.length ? "login:" ~ clientAddress : "";
        countAttempt(attemptKey, "", "login", clientAddress);

        auto name = username.strip.toLower;
        auto tenantKey = tenant.strip.toLower;
        User user;
        bool found;
        if (tenantKey.length) {
            found = users.tryFindByUsername(tenantKey, name, user);
        } else {
            auto matches = users.findByUsername(name);
            if (matches.length > 1) {
                record("", name, "login", false, "ambiguous username");
                throw new AuthenticationException("error.tenantRequired");
            }
            if (matches.length == 1) {
                user = matches[0];
                found = true;
            }
        }
        if (!found) {
            // Same work as a real check, so the response time does not reveal unknown users.
            if (dummyHash.length == 0) dummyHash = hasher.hash("timing-equaliser");
            hasher.verify(password, dummyHash);
            record("", name, "login", false, "unknown user");
            throw new AuthenticationException("error.invalidCredentials");
        }

        immutable now = clock.nowIso();
        if (user.lockedUntil.length && user.lockedUntil > now) {
            record(user.tenantId, name, "login", false, "locked");
            throw new AccountLockedException();
        }
        if (!hasher.verify(password, user.passwordHash)) {
            user.failedLogins++;
            if (user.failedLogins >= policy.maxFailedLogins) {
                user.lockedUntil = clock.iso(clock.nowUnix() + policy.lockMinutes * 60);
                record(user.tenantId, name, "lock", true, "too many failed logins");
            }
            users.save(user);
            record(user.tenantId, name, "login", false, "wrong password");
            throw new AuthenticationException("error.invalidCredentials");
        }

        // Checked after the password: neither the answer nor its timing reveals deactivated accounts.
        if (!user.active) {
            record(user.tenantId, name, "login", false, "inactive");
            throw new AuthenticationException("error.invalidCredentials");
        }

        // Checked after the password, so the status of a tenant is not revealed to unauthenticated callers.
        if (!isTenantActive(tenants, user.tenantId)) {
            record(user.tenantId, name, "login", false, "tenant suspended");
            throw new AuthenticationException("error.tenantSuspended");
        }

        user.failedLogins = 0;
        user.lockedUntil = "";
        user.lastLoginAt = now;
        if (hasher.needsRehash(user.passwordHash))
            user.passwordHash = hasher.hash(password);
        users.save(user);

        LoginResult result;
        result.user = user;
        result.principal = principalOf(user, tenancy.providerTenant);
        result.token = tokens.issue(result.principal);
        result.principal.tokenId = result.token.tokenId;
        result.principal.expiresAt = result.token.expiresAt;
        if (attempts !is null && attemptKey.length) attempts.release(attemptKey);
        record(user.tenantId, name, "login", true, clientAddress.length ? "from " ~ clientAddress : "");
        return result;
    }

    /// Principal of an access token. With the local IAM the user record decides, not the token: deactivation, locks,
    /// role changes and password changes take effect with the next request. Suspended tenants are always rejected.
    /// Throws AuthenticationException when the token is invalid, expired, revoked or outdated.
    Principal authenticate(string token) {
        auto p = tokens.verify(token);
        if (tokens.canIssue) {
            User user;
            if (!users.tryFindById(p.userId, user) || !user.active || user.tenantId != p.tenantId
                    || user.sessionVersion != p.sessionVersion
                    || (user.lockedUntil.length && user.lockedUntil > clock.nowIso()))
                throw new AuthenticationException("error.tokenInvalid");
            auto current = principalOf(user, tenancy.providerTenant);
            current.tokenId = p.tokenId;
            current.expiresAt = p.expiresAt;
            p = current;
        }
        if (!isTenantActive(tenants, p.tenantId))
            throw new AuthenticationException("error.tenantSuspended");
        return p;
    }

    /// Issues a fresh token with the current roles of the user and revokes the old one.
    LoginResult refresh(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (!tokens.canIssue) throw new AuthenticationException("error.localLoginDisabled");
        User user;
        if (!users.tryFindById(actor.userId, user) || !user.active)
            throw new AuthenticationException();
        if (user.lockedUntil.length && user.lockedUntil > clock.nowIso())
            throw new AccountLockedException();
        if (!isTenantActive(tenants, user.tenantId))
            throw new AuthenticationException("error.tenantSuspended");

        LoginResult result;
        result.user = user;
        result.principal = principalOf(user, tenancy.providerTenant);
        result.token = tokens.issue(result.principal);
        result.principal.tokenId = result.token.tokenId;
        result.principal.expiresAt = result.token.expiresAt;
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(user.tenantId, user.username, "refresh", true, "");
        return result;
    }

    void logout(const ref Principal actor) {
        if (!actor.authenticated) return;
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(actor.tenantId, actor.username, "logout", true, "");
    }

    /// Changes the own password. All tokens of the user become invalid; the result carries a new one, so that only
    /// the session that made the change goes on.
    LoginResult changePassword(const ref Principal actor, string currentPassword, string newPassword) {
        if (!actor.authenticated) throw new AuthenticationException();
        // A stolen session must not be able to guess the current password.
        immutable attemptKey = "password:" ~ actor.userId;
        countAttempt(attemptKey, actor.tenantId, "changePassword", actor.username);
        User user;
        if (!users.tryFindById(actor.userId, user))
            throw new AuthenticationException("error.localLoginDisabled");
        if (!hasher.verify(currentPassword, user.passwordHash)) {
            record(user.tenantId, user.username, "changePassword", false, "wrong current password");
            throw new ValidationException([FieldError("currentPassword", "validation.currentPassword")]);
        }
        auto errors = checkPassword(newPassword, user.username, policy.minPasswordLength);
        if (errors.length) throw new ValidationException(errors);
        user.passwordHash = hasher.hash(newPassword);
        user.passwordChangedAt = clock.nowIso();
        user.sessionVersion++;
        user.modifiedBy = user.username;
        user.modifiedAt = user.passwordChangedAt;
        users.save(user);
        if (attempts !is null) attempts.release(attemptKey);
        record(user.tenantId, user.username, "changePassword", true, "");
        return refresh(actor);
    }

    /// Own user record of the signed-in user, without the password hash. False when the identity comes from an
    /// external provider (XSUAA) and there is no local user.
    bool tryProfile(const ref Principal actor, out User user) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (!users.tryFindById(actor.userId, user))
            return false;
        user.passwordHash = null;
        return true;
    }

    /// Self-service preferences of the signed-in user: preferred UI language ("" = browser language).
    /// Unknown local users (external identity provider) are ignored.
    void updatePreferences(const ref Principal actor, string language) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (language.length && !isSupportedLanguage(language))
            throw new ValidationException([FieldError("language", "validation.type")]);
        User user;
        if (!users.tryFindById(actor.userId, user))
            return;
        user.language = language;
        user.modifiedBy = user.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(user.tenantId, user.username, "updatePreferences", true, "language=" ~ language);
    }

    /// Self-service profile of the signed-in user: display name, e-mail and preferred language. Returns the
    /// updated user (without the password hash); false for identities of an external provider (XSUAA).
    bool updateProfile(const ref Principal actor, string displayName, string email, string language, out User user) {
        if (!actor.authenticated) throw new AuthenticationException();
        FieldError[] errors;
        displayName = displayName.strip;
        email = email.strip;
        if (!displayName.length)
            errors ~= FieldError("displayName", "validation.required");
        if (email.length && !isPlausibleEmail(email))
            errors ~= FieldError("email", "validation.email");
        if (language.length && !isSupportedLanguage(language))
            errors ~= FieldError("language", "validation.type");
        if (errors.length)
            throw new ValidationException(errors);
        if (!users.tryFindById(actor.userId, user))
            return false;
        user.displayName = displayName;
        user.email = email;
        user.language = language;
        user.modifiedBy = user.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(user.tenantId, user.username, "updateProfile", true, "");
        user.passwordHash = null;
        return true;
    }

    /// Builds the principal of a user; unknown role names are ignored, provider-only roles (platform
    /// administration) only take effect in the provider tenant.
    static Principal principalOf(const ref User user, TenantId providerTenant = defaultTenant) {
        Principal p;
        p.userId = user.id;
        p.username = user.username;
        p.displayName = user.displayName.length ? user.displayName : user.username;
        p.tenantId = user.tenantId;
        p.sessionVersion = user.sessionVersion;
        p.roles = user.roles.dup;
        foreach (name; user.roles) {
            try {
                auto role = name.to!Role;
                if (isProviderRole(role) && user.tenantId != providerTenant) continue;
                foreach (s; scopesOf(role))
                    if (!p.has(s)) p.scopes ~= s;
            } catch (ConvException) {
            }
        }
        return p;
    }

    /// Counts an attempt; throws RateLimitException when there were too many.
    private void countAttempt(string key, string tenant, string action, string actor) {
        if (attempts is null || !key.length) return;
        immutable wait = attempts.acquire(key);
        if (wait <= 0) return;
        record(tenant, actor, action, false, "too many attempts");
        throw new RateLimitException(wait);
    }

    private void record(string tenant, string actor, string action, bool success, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), tenant, actor, "auth." ~ action, actor, success, detail));
    }
}
