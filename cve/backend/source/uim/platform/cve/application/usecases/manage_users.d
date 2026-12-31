module uim.platform.cve.application.usecases.manage_users;

import std.algorithm.iteration : filter;
import std.algorithm.searching : any, canFind;
import std.algorithm.sorting : sort;
import std.array : array;
import std.string : strip, toLower;
import uim.platform.cve.application.dtos;
import uim.platform.cve.application.services.role_directory;
import uim.platform.cve.application.usecases.access;
import uim.platform.cve.application.usecases.authentication : endSessions;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

/// User administration (right Users). Passwords are always generated and must be changed at the first sign-in.
/// Accounts with more rights than the caller cannot be created, changed or taken over.
class UsersUseCase : IManageUsers {
    private IRepository!User users;
    private IRepository!Session sessions;
    private RoleDirectory roles;
    private IPasswordHasher hasher;
    private IAuditLog audit;
    private IClock clock;
    private IRandom random;
    private const string[] languages;

    this(IRepository!User users, IRepository!Session sessions, RoleDirectory roles, IPasswordHasher hasher,
        IAuditLog audit, IClock clock, IRandom random, const string[] languages) {
        this.users = users;
        this.sessions = sessions;
        this.roles = roles;
        this.hasher = hasher;
        this.audit = audit;
        this.clock = clock;
        this.random = random;
        this.languages = languages;
    }

    User[] list(const Principal p, string search) {
        require(p, Scope.Users);
        auto needle = search.strip.toLower;
        auto result = users.all.filter!(u => !needle.length || u.username.canFind(needle)
            || u.displayName.toLower.canFind(needle) || u.email.toLower.canFind(needle)).array;
        result.sort!((a, b) => a.username < b.username);
        return result;
    }

    User get(const Principal p, string id) {
        require(p, Scope.Users);
        return find(id);
    }

    Issued create(const Principal p, User user) {
        require(p, Scope.Users);
        user.username = user.username.toLower;
        checkUser(user, languages);
        checkRole(p, user);
        auto password = random.password;
        user.passwordHash = hasher.hash(password);
        user.mustChangePassword = true;
        // after hashing, which yields to other requests
        if (users.all.any!(u => u.username == user.username)) throw conflict("errorDuplicate");
        stampCreated(user, random, clock, p.username);
        users.save(user);
        audit.record(p.username, "users.create", user.username);
        return Issued(user, password);
    }

    User update(const Principal p, string id, long expected, scope void delegate(ref User) @safe change) {
        require(p, Scope.Users);
        auto old = find(id);
        if (old.version_ != expected) throw conflict("errorConflict");
        requireRights(p, roles.rightsOf(old.role), "role");
        auto user = old;
        change(user);
        checkUser(user, languages);
        checkRole(p, user);
        if (!isAdmin(user)) keepAdmin(old);
        stampChanged(user, clock, p.username);
        users.save(user);
        if (!user.active) endSessions(sessions, id);
        audit.record(p.username, "users.update", user.username);
        return user;
    }

    /// Also unlocks the account and signs the user out everywhere.
    Issued resetPassword(const Principal p, string id) {
        require(p, Scope.Users);
        requireRights(p, roles.rightsOf(find(id).role), "role");
        auto password = random.password;
        auto hash = hasher.hash(password);
        // Hashing yields to other requests: continue with the current record.
        auto user = find(id);
        requireRights(p, roles.rightsOf(user.role), "role");
        user.passwordHash = hash;
        user.mustChangePassword = true;
        user.failedLogins = 0;
        user.lockedUntil = 0;
        stampChanged(user, clock, p.username);
        users.save(user);
        endSessions(sessions, id);
        audit.record(p.username, "users.password", user.username);
        return Issued(user, password);
    }

    void remove(const Principal p, string id) {
        require(p, Scope.Users);
        auto user = find(id);
        requireRights(p, roles.rightsOf(user.role), "role");
        if (id == p.userId) throw conflict("errorLastAdmin");
        keepAdmin(user);
        users.remove(id);
        endSessions(sessions, id);
        audit.record(p.username, "users.delete", user.username);
    }

    /// First start: creates the administrator. Returns the generated password, or "" when nothing is to be shown.
    string bootstrap(string username, string password) {
        if (users.all.length) return "";
        User u;
        u.username = username.toLower;
        u.displayName = "Administrator";
        u.role = administratorRole;
        u.mustChangePassword = true;
        checkUser(u, languages);
        auto generated = password.length ? "" : random.password;
        u.passwordHash = hasher.hash(password.length ? password : generated);
        stampCreated(u, random, clock, "system");
        users.save(u);
        audit.record("system", "users.create", u.username);
        return generated;
    }

    private User find(string id) {
        User u;
        if (!users.tryGet(id, u)) throw notFound();
        return u;
    }

    /// The role must exist and must not have more rights than the caller.
    private void checkRole(const Principal p, ref User user) {
        RoleDefinition role;
        if (!roles.tryFind(user.role, role)) throw invalid(FieldError("role", "errorValue"));
        user.role = role.name;
        requireRights(p, role.rights, "role");
    }

    private bool isAdmin(const User u) { return u.active && isAdministrative(roles.rightsOf(u.role)); }

    /// The last active administrator can be neither removed nor demoted.
    private void keepAdmin(const User user) {
        if (isAdmin(user) && !roles.administratorRemains(user.id)) throw conflict("errorLastAdmin");
    }
}
