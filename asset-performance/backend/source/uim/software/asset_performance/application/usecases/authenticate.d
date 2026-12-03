/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.usecases.authenticate;

import std.string : strip, toLower;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.application.services;

@safe:

/// Local login (username/password -> JWT) with brute-force protection.
class AuthenticateUseCase : IAuthenticate {
    enum maxFailedAttempts = 5;
    enum lockSeconds = 300;

    private IUserRepository users;
    private IPasswordHasher hasher;
    private ITokenService tokens;
    private IClock clock;

    private struct Attempts { int failed; long lockedUntil; }
    private Attempts[string] attempts;
    // Hash of a random password: verifying against it keeps timing similar for unknown users.
    private string dummyHash;

    this(IUserRepository users, IPasswordHasher hasher, ITokenService tokens, IClock clock) {
        this.users = users;
        this.hasher = hasher;
        this.tokens = tokens;
        this.clock = clock;
        this.dummyHash = hasher.hash("dummy-password-0");
    }

    LoginResponse login(LoginRequest request) {
        immutable username = request.username.strip.toLower;
        if (username.length == 0 || request.password.length == 0)
            throw new AuthenticationException("invalidCredentials", "Invalid username or password");

        immutable now = clock.nowUnix();
        if (auto a = username in attempts)
            if (a.lockedUntil > now)
                throw new AuthenticationException("accountLocked", "Too many failed attempts, try again later");

        User user;
        immutable found = users.tryFindByUsername(username, user);
        immutable ok = hasher.verify(request.password, found ? user.passwordHash : dummyHash) && found;
        if (!ok) {
            auto a = attempts.require(username, Attempts.init);
            a.failed++;
            if (a.failed >= maxFailedAttempts) { a.lockedUntil = now + lockSeconds; a.failed = 0; }
            attempts[username] = a;
            throw new AuthenticationException("invalidCredentials", "Invalid username or password");
        }
        if (!user.active) throw new AuthenticationException("accountDisabled", "Account is disabled");

        attempts.remove(username);
        user.lastLoginAt = clock.nowIso();
        users.save(user);

        auto principal = toPrincipal(user);
        auto issued = tokens.issue(principal);
        return LoginResponse(issued.token, issued.expiresAt, UserDto.from(user), principal);
    }

    /// Re-validates a local token's subject against the user store, so that disabled users
    /// and role changes take effect immediately. XSUAA principals pass through.
    Principal principalOf(in Principal tokenPrincipal) {
        if (tokenPrincipal.authSource != "local") return Principal(tokenPrincipal.userId, tokenPrincipal.username,
            tokenPrincipal.displayName, tokenPrincipal.email, tokenPrincipal.tenant, tokenPrincipal.roles.dup,
            tokenPrincipal.language, tokenPrincipal.authSource);
        User user;
        if (!users.tryFindByUsername(tokenPrincipal.username, user) || !user.active)
            throw new AuthenticationException("sessionInvalid", "Session is no longer valid");
        return toPrincipal(user);
    }

    void changePassword(in Principal p, string currentPassword, string newPassword) {
        if (p.isAnonymous) throw new AuthenticationException();
        if (p.authSource != "local") throw new DomainException("externalIdentity", "Password is managed by the identity provider");
        User user;
        if (!users.tryFindByUsername(p.username, user)) throw new NotFoundException("User");
        if (!hasher.verify(currentPassword, user.passwordHash))
            throw new ValidationException(["currentPassword:wrong"]);
        auto errors = EntityValidator.validatePassword(newPassword);
        if (errors.length) throw new ValidationException(errors);
        user.passwordHash = hasher.hash(newPassword);
        user.modifiedBy = p.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
    }

    static Principal toPrincipal(in User u) pure nothrow {
        return Principal(u.id, u.username, u.displayName.length ? u.displayName : u.username, u.email,
            u.tenantId, u.roles.dup, u.language, "local");
    }
}
