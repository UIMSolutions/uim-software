module uim.platform.cve.application.usecases.manage_roles;

import std.algorithm.searching : any;
import std.algorithm.sorting : sort;
import std.uni : icmp;
import uim.platform.cve.application.dtos;
import uim.platform.cve.application.services.role_directory;
import uim.platform.cve.application.usecases.access;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

/// Role administration (right Roles). Nobody can grant a right that they do not hold, or change a role that has
/// one. Changes take effect with the next request of the users concerned.
class RolesUseCase : IManageRoles {
    private IRepository!RoleDefinition roles;
    private IRepository!User users;
    private RoleDirectory directory;
    private IAuditLog audit;
    private IClock clock;
    private IRandom random;

    this(IRepository!RoleDefinition roles, IRepository!User users, RoleDirectory directory, IAuditLog audit,
        IClock clock, IRandom random) {
        this.roles = roles;
        this.users = users;
        this.directory = directory;
        this.audit = audit;
        this.clock = clock;
        this.random = random;
    }

    RoleView[] list(const Principal p) {
        if (!p.has(Scope.Users)) require(p, Scope.Roles);
        long[string] count;
        foreach (u; users.all) count[u.role]++;
        RoleView[] result;
        foreach (r; directory.all) result ~= RoleView(r, count.get(r.name, 0));
        result[builtInRoles.length .. $].sort!((a, b) => icmp(a.role.name, b.role.name) < 0);
        return result;
    }

    RoleView get(const Principal p, string id) {
        foreach (v; list(p)) if (v.role.id == id) return v;
        throw notFound();
    }

    RoleDefinition create(const Principal p, RoleDefinition role) {
        require(p, Scope.Roles);
        role.rights = normalized(role.rights);
        check(role);
        requireRights(p, role.rights);
        RoleDefinition existing;
        if (directory.tryFind(role.name, existing)) throw conflict("errorDuplicate");
        stampCreated(role, random, clock, p.username);
        roles.save(role);
        audit.record(p.username, "roles.create", role.name);
        return role;
    }

    RoleDefinition update(const Principal p, string id, long expected,
        scope void delegate(ref RoleDefinition) @safe change) {
        require(p, Scope.Roles);
        auto old = find(id);
        if (old.version_ != expected) throw conflict("errorConflict");
        auto role = old;
        role.rights = old.rights.dup;
        change(role);
        role.name = old.name;
        role.rights = normalized(role.rights);
        check(role);
        requireRights(p, old.rights);
        requireRights(p, role.rights);
        if (isAdministrative(old.rights) && !isAdministrative(role.rights)
                && !directory.administratorRemains("", role.name))
            throw conflict("errorLastAdmin");
        stampChanged(role, clock, p.username);
        roles.save(role);
        audit.record(p.username, "roles.update", role.name);
        return role;
    }

    void remove(const Principal p, string id) {
        require(p, Scope.Roles);
        auto role = find(id);
        requireRights(p, role.rights);
        if (users.all.any!(u => u.role == role.name)) throw conflict("errorRoleInUse");
        roles.remove(id);
        audit.record(p.username, "roles.delete", role.name);
    }

    /// A stored role; the built-in ones cannot be changed.
    private RoleDefinition find(string id) {
        RoleDefinition role;
        if (!directory.tryGet(id, role)) throw notFound();
        if (role.builtIn) throw forbidden();
        return role;
    }
}
