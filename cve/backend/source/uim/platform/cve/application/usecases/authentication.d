module uim.platform.cve.application.usecases.authentication;

import std.algorithm.searching : findSplit;
import std.digest : LetterCase, toHexString;
import std.digest.sha : sha256Of;
import std.string : representation, strip, toLower;
import uim.platform.cve.application.dtos;
import uim.platform.cve.application.services.role_directory;
import uim.platform.cve.application.usecases.access;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

struct AuthPolicy {
    long maxFailedLogins = 5;
    long lockSeconds = 900;
    long sessionSeconds = 43_200;
    size_t minPasswordLength = 12;
}

/// Sign-in with short-lived access tokens and a rotating refresh token per session.
class AuthenticationUseCase : IAuthentication {
    /// Two tabs may refresh with the same token at the same time.
    private enum graceSeconds = 20;

    private IRepository!User users;
    private IRepository!Session sessions;
    private RoleDirectory roles;
    private IPasswordHasher hasher;
    private ITokenService tokens;
    private IAuditLog audit;
    private IClock clock;
    private IRandom random;
    private AuthPolicy policy;
    private const string[] languages;
    private string decoyHash;

    this(IRepository!User users, IRepository!Session sessions, RoleDirectory roles, IPasswordHasher hasher,
        ITokenService tokens, IAuditLog audit, IClock clock, IRandom random, AuthPolicy policy, const string[] languages) {
        this.users = users;
        this.sessions = sessions;
        this.roles = roles;
        this.hasher = hasher;
        this.tokens = tokens;
        this.audit = audit;
        this.clock = clock;
        this.random = random;
        this.policy = policy;
        this.languages = languages;
        this.decoyHash = hasher.hash(random.token);
    }

    /// Unknown, inactive and locked users get the same answer, after the same work, as a wrong password.
    Login login(string username, string password) {
        auto name = username.strip.toLower;
        User user;
        auto found = tryFindByName(name, user);
        if (password.length > 1024) password = "";
        immutable matches = hasher.verify(password, found ? user.passwordHash : decoyHash);

        // Checking the password yields to other requests: continue with the current record.
        found = found && users.tryGet(user.id, user);
        if (!found || !user.active || user.lockedUntil > clock.now) {
            audit.record(name, "login", name, false);
            throw unauthenticated("errorCredentials");
        }
        if (!matches) {
            if (++user.failedLogins >= policy.maxFailedLogins) {
                user.lockedUntil = clock.now + policy.lockSeconds;
                user.failedLogins = 0;
                audit.record(name, "lock", name, false);
            }
            users.save(user);
            audit.record(name, "login", name, false);
            throw unauthenticated("errorCredentials");
        }
        user.failedLogins = 0;
        user.lockedUntil = 0;
        user.lastLoginAt = clock.iso;
        if (hasher.outdated(user.passwordHash)) user.passwordHash = hasher.hash(password);
        users.save(user);
        purgeSessions();
        audit.record(name, "login", name);
        return open(user);
    }

    /// Exchanges the refresh token. A token that was already exchanged means it was copied: the session ends.
    Login refresh(string refreshToken) {
        Session s;
        User user;
        auto parts = refreshToken.findSplit(".");
        if (!sessions.tryGet(parts[0], s) || s.expiresAt <= clock.now) throw unauthenticated();
        if (!users.tryGet(s.userId, user) || !user.active) throw unauthenticated();

        Login result;
        result.user = user;
        result.expiresAt = s.expiresAt;
        immutable hash = digest(parts[2]);
        if (hash == s.refreshHash) {
            auto secret = random.token;
            s.previousHash = s.refreshHash;
            s.refreshHash = digest(secret);
            s.rotatedAt = clock.now;
            sessions.save(s);
            result.refreshToken = s.id ~ "." ~ secret;
        } else if (hash != s.previousHash || clock.now > s.rotatedAt + graceSeconds) {
            sessions.remove(s.id);
            audit.record(user.username, "refresh", user.username, false);
            throw unauthenticated();
        }
        result.accessToken = tokens.issue(principalOf(user, s.id));
        return result;
    }

    /// Principal of an access token with the current permissions: signing out, deactivating a user and
    /// changing a role take effect with the next request.
    Principal authenticate(string accessToken) {
        auto claimed = tokens.verify(accessToken);
        if (!tokens.canIssue) return claimed;
        Session s;
        User user;
        if (!sessions.tryGet(claimed.sessionId, s) || s.userId != claimed.userId || s.expiresAt <= clock.now
                || !users.tryGet(s.userId, user) || !user.active)
            throw unauthenticated();
        return principalOf(user, s.id);
    }

    Principal resume(string refreshToken) {
        Session s;
        User user;
        auto parts = refreshToken.findSplit(".");
        if (!sessions.tryGet(parts[0], s) || digest(parts[2]) != s.refreshHash || s.expiresAt <= clock.now
                || !users.tryGet(s.userId, user) || !user.active)
            throw unauthenticated();
        return principalOf(user, s.id);
    }

    /// Ends the session of a refresh token, also when the access token has expired already.
    void logout(string refreshToken) {
        Session s;
        auto parts = refreshToken.findSplit(".");
        if (!sessions.tryGet(parts[0], s)) return;
        immutable hash = digest(parts[2]);
        if (hash != s.refreshHash && hash != s.previousHash) return;
        sessions.remove(s.id);
        User user;
        if (users.tryGet(s.userId, user)) audit.record(user.username, "logout", user.username);
    }

    /// Changes the own password and ends all sessions; returns a new one.
    Login changePassword(const Principal p, string current, string replacement) {
        auto user = self(p);
        if (current.length > 1024 || !hasher.verify(current, user.passwordHash)) {
            audit.record(p.username, "password", p.username, false);
            throw invalid(FieldError("currentPassword", "errorCurrentPassword"));
        }
        checkPassword(replacement, user.username, policy.minPasswordLength, "newPassword");
        if (replacement == current) throw invalid(FieldError("newPassword", "errorPassword"));
        auto hash = hasher.hash(replacement);
        user = self(p);
        user.passwordHash = hash;
        user.mustChangePassword = false;
        stampChanged(user, clock, p.username);
        users.save(user);
        endSessions(sessions, user.id);
        audit.record(p.username, "password", p.username);
        return open(user);
    }

    User profile(const Principal p) { return self(p); }

    User updateProfile(const Principal p, scope void delegate(ref User) @safe change) {
        auto user = self(p);
        change(user);
        checkUser(user, languages);
        stampChanged(user, clock, p.username);
        users.save(user);
        audit.record(p.username, "profile", p.username);
        return user;
    }

    private User self(const Principal p) {
        User user;
        if (!users.tryGet(p.userId, user)) throw forbidden();   // XSUAA users have no local account
        return user;
    }

    private Login open(User user) {
        Session s;
        stampCreated(s, random, clock, user.username);
        auto secret = random.token;
        s.userId = user.id;
        s.refreshHash = digest(secret);
        s.rotatedAt = clock.now;
        s.expiresAt = clock.now + policy.sessionSeconds;
        sessions.save(s);
        return Login(tokens.issue(principalOf(user, s.id)), s.id ~ "." ~ secret, s.expiresAt, user);
    }

    private bool tryFindByName(string name, out User user) {
        foreach (u; users.all) if (u.username == name) {
            user = u;
            return true;
        }
        return false;
    }

    private void purgeSessions() {
        foreach (s; sessions.all) if (s.expiresAt <= clock.now) sessions.remove(s.id);
    }

    private Principal principalOf(User u, string sessionId) {
        return Principal(u.id, u.username, u.displayName, sessionId, roles.rightsOf(u.role), u.mustChangePassword);
    }

    private static string digest(string secret) {
        return toHexString!(LetterCase.lower)(sha256Of(secret.representation)).idup;
    }
}

void endSessions(IRepository!Session sessions, string userId) {
    foreach (s; sessions.all) if (s.userId == userId) sessions.remove(s.id);
}
