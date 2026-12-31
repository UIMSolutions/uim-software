module uim.platform.cve.application.services.role_directory;

import std.algorithm.searching : any;
import std.uni : icmp;
import uim.platform.cve.domain;
import uim.platform.cve.ports.repositories;

@safe:

/// Built-in and stored roles in one place.
class RoleDirectory {
    private IRepository!RoleDefinition roles;
    private IRepository!User users;

    this(IRepository!RoleDefinition roles, IRepository!User users) {
        this.roles = roles;
        this.users = users;
    }

    RoleDefinition[] all() {
        RoleDefinition[] result;
        foreach (r; builtInRoles) result ~= copy(r);
        return result ~ roles.all;
    }

    /// Names are compared without case, so that no two roles look alike.
    bool tryFind(string name, out RoleDefinition role) {
        foreach (r; all) if (icmp(r.name, name) == 0) {
            role = r;
            return true;
        }
        return false;
    }

    bool tryGet(string id, out RoleDefinition role) {
        foreach (r; all) if (r.id == id) {
            role = r;
            return true;
        }
        return false;
    }

    /// None for a role that does not exist.
    Scope[] rightsOf(string name) {
        foreach (r; all) if (r.name == name) return r.rights;
        return null;
    }

    /// Whether an active administrator remains, apart from `userId` and from everyone with the role `roleName`.
    bool administratorRemains(string userId, string roleName = null) {
        return users.all.any!(u => u.active && u.id != userId && (!roleName.length || u.role != roleName)
            && isAdministrative(rightsOf(u.role)));
    }

    private static RoleDefinition copy(const RoleDefinition r) {
        RoleDefinition c;
        c.id = r.id;
        c.name = r.name;
        c.description = r.description;
        c.rights = r.rights.dup;
        return c;
    }
}
