/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.authentication;

import std.conv : ConvException, to;
import std.string : strip, toLower;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.application.usecases.notifications;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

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

/// Login, token refresh, logout and password change (local IAM with JWT).
class AuthenticationUseCase {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private ITokenService tokens;
    private IAuditLog audit;
    private IClock clock;
    private AuthPolicy policy;
    private RoleResolver resolver;
    private TenantDirectory tenants;
    private NotificationsUseCase notifier;
    private string dummyHash;

    this(IUserRepository users, IPasswordHasher hasher, ITokenService tokens, IAuditLog audit, IClock clock,
        AuthPolicy policy, RoleResolver resolver, TenantDirectory tenants, NotificationsUseCase notifier = null) {
        this.users = users;
        this.hasher = hasher;
        this.tokens = tokens;
        this.audit = audit;
        this.clock = clock;
        this.policy = policy;
        this.resolver = resolver;
        this.tenants = tenants;
        this.notifier = notifier;
    }

    /// Signs a user of a tenant in (empty tenant: the provider tenant). Unknown tenants and users get the same
    /// answer as a wrong password; suspended tenants are rejected.
    LoginResult login(string tenant, string username, string password) {
        if (!tokens.canIssue)
            throw new AuthenticationException("error.localLoginDisabled");

        auto tenantId = tenant.strip.toLower;
        if (!tenantId.length) tenantId = tenants.providerTenant;
        auto name = username.strip.toLower;
        if (tenants.exists(tenantId) && !tenants.isActive(tenantId)) {
            record(tenantId, name, "login", false, "tenant suspended");
            throw new AuthenticationException("error.tenantSuspended");
        }
        User user;
        if (!tenants.exists(tenantId) || !users.tryFindByUsername(tenantId, name, user)) {
            // Same work as a real check, so the response time does not reveal unknown users.
            if (dummyHash.length == 0) dummyHash = hasher.hash("timing-equaliser");
            hasher.verify(password, dummyHash);
            record(tenantId, name, "login", false, "unknown user");
            throw new AuthenticationException("error.invalidCredentials");
        }

        immutable now = clock.nowIso();
        if (user.lockedUntil.length && user.lockedUntil > now) {
            record(user.tenantId, name, "login", false, "locked");
            throw new AccountLockedException();
        }
        if (!user.active) {
            record(user.tenantId, name, "login", false, "inactive");
            throw new AuthenticationException("error.invalidCredentials");
        }
        if (!hasher.verify(password, user.passwordHash)) {
            user.failedLogins++;
            if (user.failedLogins >= policy.maxFailedLogins) {
                user.lockedUntil = clock.iso(clock.nowUnix() + policy.lockMinutes * 60);
                record(user.tenantId, name, "lock", true, "too many failed logins");
                if (notifier !is null)
                    notifier.broadcast(user.tenantId, Scope.Admin, NotificationMessage("Warning", "security",
                        "notification.accountLocked", [user.username], "users", user.id));
            }
            users.save(user);
            record(user.tenantId, name, "login", false, "wrong password");
            throw new AuthenticationException("error.invalidCredentials");
        }

        user.failedLogins = 0;
        user.lockedUntil = "";
        user.lastLoginAt = now;
        users.save(user);

        LoginResult result;
        result.user = user;
        result.principal = resolver.principalOf(user);
        result.token = tokens.issue(result.principal);
        result.principal.tokenId = result.token.tokenId;
        result.principal.expiresAt = result.token.expiresAt;
        record(user.tenantId, name, "login", true, "");
        return result;
    }

    /// Issues a fresh token with the current roles of the user and revokes the old one.
    LoginResult refresh(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (!tokens.canIssue) throw new AuthenticationException("error.localLoginDisabled");
        User user;
        if (!users.tryFindById(actor.userId, user) || !user.active || user.tenantId != actor.tenantId)
            throw new AuthenticationException();
        if (!tenants.isActive(user.tenantId))
            throw new AuthenticationException("error.tenantSuspended");
        if (user.lockedUntil.length && user.lockedUntil > clock.nowIso())
            throw new AccountLockedException();

        LoginResult result;
        result.user = user;
        result.principal = resolver.principalOf(user);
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

    void changePassword(const ref Principal actor, string currentPassword, string newPassword) {
        if (!actor.authenticated) throw new AuthenticationException();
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
        user.modifiedBy = user.username;
        user.modifiedAt = user.passwordChangedAt;
        users.save(user);
        record(user.tenantId, user.username, "changePassword", true, "");
        if (notifier !is null)
            notifier.notifyUser(user.tenantId, user.username, NotificationMessage("Success", "security",
                "notification.passwordChanged", null, "", ""));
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
        if (language.length && language != "en" && language != "de")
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
        if (language.length && language != "en" && language != "de")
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

    /// name@domain.tld, no spaces.
    static bool isPlausibleEmail(string s) pure {
        import std.string : indexOf, lastIndexOf;
        immutable at = s.indexOf('@');
        immutable dot = s.lastIndexOf('.');
        return at > 0 && dot > at + 1 && dot < cast(long) s.length - 1 && s.indexOf(' ') < 0 && s.indexOf('@', at + 1) < 0;
    }

    /// Builds the principal of a user (built-in and custom roles; unknown role names are ignored).
    Principal principalOf(const ref User user) {
        return resolver.principalOf(user);
    }

    private void record(string tenant, string actor, string action, bool success, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), tenant, actor, "auth." ~ action, actor, success, detail));
    }
}
