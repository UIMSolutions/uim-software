/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.application.usecases.authentication;

import std.conv : ConvException, to;
import std.string : strip, toLower;
import uim.platform.etd.application.services;
import uim.platform.etd.domain;
import uim.platform.etd.ports;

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
    private string dummyHash;

    this(IUserRepository users, IPasswordHasher hasher, ITokenService tokens, IAuditLog audit, IClock clock,
        AuthPolicy policy) {
        this.users = users;
        this.hasher = hasher;
        this.tokens = tokens;
        this.audit = audit;
        this.clock = clock;
        this.policy = policy;
    }

    LoginResult login(string username, string password) {
        if (!tokens.canIssue)
            throw new AuthenticationException("error.localLoginDisabled");

        auto name = username.strip.toLower;
        User user;
        if (!users.tryFindByUsername(name, user)) {
            // Same work as a real check, so the response time does not reveal unknown users.
            if (dummyHash.length == 0) dummyHash = hasher.hash("timing-equaliser");
            hasher.verify(password, dummyHash);
            record("", name, "login", false, "unknown user");
            throw new AuthenticationException("error.invalidCredentials");
        }

        immutable now = clock.nowIso();
        if (user.isLocked(now)) {
            record(user.tenantId, name, "login", false, "locked");
            throw new AccountLockedException();
        }
        if (user.lockedUntil.length) {
            // The lock has expired: start counting again instead of locking after one more mistake.
            user.lockedUntil = "";
            user.failedLogins = 0;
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
            }
            users.save(user);
            record(user.tenantId, name, "login", false, "wrong password");
            throw new AuthenticationException("error.invalidCredentials");
        }

        user.failedLogins = 0;
        user.lockedUntil = "";
        user.lastLoginAt = now;
        if (hasher.needsRehash(user.passwordHash)) user.passwordHash = hasher.hash(password);
        users.save(user);

        record(user.tenantId, name, "login", true, "");
        return issueFor(user);
    }

    /// Verifies a token. With the local IAM the user record decides: roles are the current ones, and
    /// deactivated or locked users and ended sessions are rejected at once, not only at token expiry.
    Principal authenticate(string token) {
        auto claimed = tokens.verify(token);
        if (!tokens.canIssue) return claimed;
        User user;
        if (!users.tryFindById(claimed.userId, user) || !user.active || user.isLocked(clock.nowIso())
                || user.tokenVersion != claimed.tokenVersion)
            throw new AuthenticationException("error.tokenInvalid");
        auto principal = principalOf(user);
        principal.tokenId = claimed.tokenId;
        principal.expiresAt = claimed.expiresAt;
        return principal;
    }

    /// Issues a fresh token with the current roles of the user and revokes the old one.
    LoginResult refresh(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (!tokens.canIssue) throw new AuthenticationException("error.localLoginDisabled");
        User user;
        if (!users.tryFindById(actor.userId, user) || !user.active)
            throw new AuthenticationException();
        if (user.isLocked(clock.nowIso()))
            throw new AccountLockedException();

        auto result = issueFor(user);
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(user.tenantId, user.username, "refresh", true, "");
        return result;
    }

    void logout(const ref Principal actor) {
        if (!actor.authenticated) return;
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(actor.tenantId, actor.username, "logout", true, "");
    }

    /// Changes the own password, ends all sessions of the user and returns a new token for this one.
    LoginResult changePassword(const ref Principal actor, string currentPassword, string newPassword) {
        if (!actor.authenticated) throw new AuthenticationException();
        User user;
        if (!users.tryFindById(actor.userId, user))
            throw new AuthenticationException("error.localLoginDisabled");
        if (!hasher.verify(currentPassword, user.passwordHash)) {
            record(user.tenantId, user.username, "changePassword", false, "wrong current password");
            throw new ValidationException([FieldError("currentPassword", "validation.currentPassword")]);
        }
        auto errors = checkPassword(newPassword, user.username, policy.minPasswordLength);
        if (newPassword == currentPassword)
            errors ~= FieldError("password", "validation.passwordReuse");
        if (errors.length) throw new ValidationException(errors);
        user.passwordHash = hasher.hash(newPassword);
        user.mustChangePassword = false;
        user.tokenVersion++;
        user.passwordChangedAt = clock.nowIso();
        user.modifiedBy = user.username;
        user.modifiedAt = user.passwordChangedAt;
        users.save(user);
        record(user.tenantId, user.username, "changePassword", true, "");
        return issueFor(user);
    }

    /// Self-service: stores the preferred language of the signed-in user.
    void setLanguage(const ref Principal actor, string language) {
        if (!actor.authenticated) throw new AuthenticationException();
        auto code = normalizeLanguage(language);
        if (!code.length)
            throw new ValidationException([FieldError("language", "validation.language", [language])]);
        User user;
        if (!users.tryFindById(actor.userId, user))
            throw new AuthenticationException("error.localLoginDisabled");
        user.language = code;
        user.modifiedBy = user.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
    }

    private LoginResult issueFor(User user) {
        LoginResult result;
        result.user = user;
        result.principal = principalOf(user);
        result.token = tokens.issue(result.principal);
        result.principal.tokenId = result.token.tokenId;
        result.principal.expiresAt = result.token.expiresAt;
        return result;
    }

    /// Builds the principal of a user; unknown role names are ignored.
    static Principal principalOf(const ref User user) {
        Principal p;
        p.userId = user.id;
        p.username = user.username;
        p.displayName = user.displayName.length ? user.displayName : user.username;
        p.tenantId = user.tenantId;
        p.roles = user.roles.dup;
        p.tokenVersion = user.tokenVersion;
        p.mustChangePassword = user.mustChangePassword;
        foreach (name; user.roles) {
            try {
                foreach (s; scopesOf(name.to!Role))
                    if (!p.has(s)) p.scopes ~= s;
            } catch (ConvException) {
            }
        }
        return p;
    }

    private void record(string tenant, string actor, string action, bool success, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), tenant, actor, "auth." ~ action, actor, success, detail));
    }
}
