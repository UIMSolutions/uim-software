/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.usecases.authentication;

import std.conv : ConvException, to;
import std.string : strip, toLower;
import vibe.data.json : Json;
import uim.platform.ewm.application.services;
import uim.platform.ewm.domain;
import uim.platform.ewm.ports;

@safe:

/// Lockout and password rules of the local IAM.
struct AuthPolicy {
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    size_t minPasswordLength = 10;
    long maxSessionHours = 12;
}

struct LoginResult {
    IssuedToken token;
    User user;
    Principal principal;
}

/// Login, token check, refresh, logout, own profile and password change (local IAM with JWT).
class AuthenticationUseCase {
    private IUserRepository users;
    private IPasswordHasher hasher;
    private ITokenService tokens;
    private IAuditLog audit;
    private IClock clock;
    private AuthPolicy policy;
    private IRateLimiter limiter;
    private string dummyHash;

    this(IUserRepository users, IPasswordHasher hasher, ITokenService tokens, IAuditLog audit, IClock clock,
        AuthPolicy policy, IRateLimiter limiter = null) {
        this.users = users;
        this.hasher = hasher;
        this.tokens = tokens;
        this.audit = audit;
        this.clock = clock;
        this.policy = policy;
        this.limiter = limiter;
        this.dummyHash = hasher.hash("timing-equaliser");
    }

    /// Signs a user in. Failed attempts count against the account (lockout) and the client address (rate limit).
    LoginResult login(string username, string password, string clientAddress = "") {
        if (!tokens.canIssue)
            throw new AuthenticationException("error.localLoginDisabled");
        immutable source = "login:" ~ clientAddress;
        throttle(source);

        auto name = username.strip.toLower;
        User user;
        if (!users.tryFindByUsername(name, user)) {
            // Same work as a real check, so the response time does not reveal unknown users.
            hasher.verify(password, dummyHash);
            failed(source);
            record("", name, "login", false, "unknown user");
            throw new AuthenticationException("error.invalidCredentials");
        }

        immutable now = clock.nowIso();
        if (isLocked(user, now)) {
            failed(source);
            record(user.tenantId, name, "login", false, "locked");
            throw new AccountLockedException();
        }
        if (user.lockedUntil.length) {   // an expired lock grants a full set of attempts again
            user.lockedUntil = "";
            user.failedLogins = 0;
        }
        if (!hasher.verify(password, user.passwordHash)) {
            failed(source);
            user.failedLogins++;
            if (user.failedLogins >= policy.maxFailedLogins) {
                user.lockedUntil = clock.iso(clock.nowUnix() + policy.lockMinutes * 60);
                record(user.tenantId, name, "lock", true, "too many failed logins");
            }
            users.save(user);
            record(user.tenantId, name, "login", false, "wrong password");
            throw new AuthenticationException("error.invalidCredentials");
        }
        if (!user.active) {
            failed(source);
            record(user.tenantId, name, "login", false, "inactive");
            throw new AuthenticationException("error.invalidCredentials");
        }

        user.failedLogins = 0;
        user.lastLoginAt = now;
        if (hasher.needsRehash(user.passwordHash))
            user.passwordHash = hasher.hash(password);
        users.save(user);
        record(user.tenantId, name, "login", true, "");
        return issueFor(user, clock.nowUnix());
    }

    /// Verifies a token and returns the principal with the user's current state: roles, activation and
    /// ended sessions take effect at once, not only when the token expires.
    Principal authenticate(string token) {
        auto claimed = tokens.verify(token);
        if (!tokens.canIssue) return claimed;   // XSUAA: identities and scopes come from the token

        User user;
        if (!users.tryFindById(claimed.userId, user) || !user.active || isLocked(user, clock.nowIso()))
            throw new AuthenticationException("error.tokenInvalid");
        if (user.tokenVersion != claimed.tokenVersion)
            throw new AuthenticationException("error.sessionEnded");
        auto p = principalOf(user);
        p.tokenId = claimed.tokenId;
        p.expiresAt = claimed.expiresAt;
        p.signedInAt = claimed.signedInAt;
        return p;
    }

    /// Issues a fresh token with the current roles of the user and revokes the old one.
    /// A session ends `maxSessionHours` after the sign-in, however often it is refreshed.
    LoginResult refresh(const ref Principal actor) {
        if (!tokens.canIssue) throw new AuthenticationException("error.localLoginDisabled");
        auto user = currentUser(actor);
        if (policy.maxSessionHours > 0 && clock.nowUnix() - actor.signedInAt >= policy.maxSessionHours * 3600)
            throw new AuthenticationException("error.tokenExpired");
        auto result = issueFor(user, actor.signedInAt);
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(user.tenantId, user.username, "refresh", true, "");
        return result;
    }

    void logout(const ref Principal actor) {
        if (!actor.authenticated) return;
        tokens.revoke(actor.tokenId, actor.expiresAt);
        record(actor.tenantId, actor.username, "logout", true, "");
    }

    /// Changes the own password. All other sessions end; the result carries a new token for this one.
    LoginResult changePassword(const ref Principal actor, string currentPassword, string newPassword) {
        auto user = currentUser(actor);
        immutable source = "password:" ~ user.id;
        throttle(source);
        if (!hasher.verify(currentPassword, user.passwordHash)) {
            failed(source);
            record(user.tenantId, user.username, "changePassword", false, "wrong current password");
            throw new ValidationException([FieldError("currentPassword", "validation.currentPassword")]);
        }
        auto errors = checkPassword(newPassword, user.username, policy.minPasswordLength);
        if (newPassword == currentPassword)
            errors ~= FieldError("password", "validation.passwordReuse");
        if (errors.length) throw new ValidationException(errors);
        user.passwordHash = hasher.hash(newPassword);
        user.passwordChangedAt = clock.nowIso();
        user.mustChangePassword = false;
        user.tokenVersion++;
        user.modifiedBy = user.username;
        user.modifiedAt = user.passwordChangedAt;
        users.save(user);
        record(user.tenantId, user.username, "changePassword", true, "");
        return issueFor(user, clock.nowUnix());
    }

    /// Own profile of the signed-in user.
    User profile(const ref Principal actor) {
        return currentUser(actor);
    }

    /// Changes display name, e-mail or language of the own user.
    User updateProfile(const ref Principal actor, Json payload) {
        auto user = currentUser(actor);
        FieldError[] errors;
        applyProfile(user, payload, errors);
        if (errors.length) throw new ValidationException(errors);
        user.modifiedBy = user.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        record(user.tenantId, user.username, "updateProfile", true, "");
        return user;
    }

    /// Builds the principal of a user; unknown role names are ignored.
    static Principal principalOf(const ref User user) {
        Principal p;
        p.userId = user.id;
        p.username = user.username;
        p.displayName = user.displayName.length ? user.displayName : user.username;
        p.tenantId = user.tenantId;
        p.tokenVersion = user.tokenVersion;
        p.mustChangePassword = user.mustChangePassword;
        p.roles = user.roles.dup;
        foreach (name; user.roles) {
            try {
                foreach (s; scopesOf(name.to!Role))
                    if (!p.has(s)) p.scopes ~= s;
            } catch (ConvException) {
            }
        }
        return p;
    }

    private LoginResult issueFor(User user, long signedInAt) {
        LoginResult result;
        result.user = user;
        result.principal = principalOf(user);
        result.principal.signedInAt = signedInAt;
        result.token = tokens.issue(result.principal);
        result.principal.tokenId = result.token.tokenId;
        result.principal.expiresAt = result.token.expiresAt;
        return result;
    }

    /// User record of an authenticated principal of the local IAM.
    private User currentUser(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        if (!tokens.canIssue) throw new AuthenticationException("error.localLoginDisabled");
        User user;
        if (!users.tryFindById(actor.userId, user) || !user.active)
            throw new AuthenticationException();
        if (isLocked(user, clock.nowIso()))
            throw new AccountLockedException();
        return user;
    }

    private void throttle(string source) {
        if (limiter is null) return;
        immutable wait = limiter.retryAfter(source);
        if (wait > 0) throw new RateLimitException(wait);
    }

    private void failed(string source) {
        if (limiter !is null) limiter.hit(source);
    }

    private void record(string tenant, string actor, string action, bool success, string detail) {
        if (audit !is null)
            audit.record(AuditEvent(clock.nowIso(), tenant, actor, "auth." ~ action, actor, success, detail));
    }
}
