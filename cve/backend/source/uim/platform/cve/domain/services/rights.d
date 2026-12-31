module uim.platform.cve.domain.services.rights;

import std.algorithm.searching : all, any, canFind;
import std.ascii : isAlpha, isAlphaNum;
import std.traits : EnumMembers;
import uim.platform.cve.domain.entities;
import uim.platform.cve.domain.enumerations;
import uim.platform.cve.domain.services.rules : Checks;

@safe:

immutable Scope[] allRights = [EnumMembers!Scope];

/// Name of the built-in role with all rights.
enum administratorRole = "Administrator";

/// Roles every installation has. They cannot be changed.
immutable RoleDefinition[] builtInRoles = [
    builtIn("Viewer", [Scope.Display]),
    builtIn("Analyst", [Scope.Display, Scope.Vulnerabilities, Scope.Assets, Scope.Findings]),
    builtIn("Manager", [Scope.Display, Scope.Vulnerabilities, Scope.Assets, Scope.Findings, Scope.Approve]),
    builtIn(administratorRole, [EnumMembers!Scope])
];

private immutable(RoleDefinition) builtIn(string name, immutable Scope[] rights) pure {
    immutable RoleDefinition r = {id: name, name: name, rights: rights};
    return r;
}

/// True when `held` contains every right of `wanted`. Nobody can hand out or take over more than they hold.
bool covers(const Scope[] held, const Scope[] wanted) pure {
    return wanted.all!(r => held.canFind(r));
}

/// Someone with these rights can repair every authorization problem; at least one such user must remain.
bool isAdministrative(const Scope[] rights) pure {
    return covers(rights, [Scope.Users, Scope.Roles]);
}

/// Sorted and without duplicates. Maintaining records includes reading them.
Scope[] normalized(const Scope[] rights) pure {
    immutable maintains = rights.any!(r => r >= Scope.Vulnerabilities && r <= Scope.Approve);
    Scope[] result;
    foreach (r; allRights)
        if (rights.canFind(r) || (r == Scope.Display && maintains)) result ~= r;
    return result;
}

void check(const ref RoleDefinition r) {
    Checks c;
    c.that(r.name.length >= 3 && r.name.length <= 40 && isAlpha(r.name[0]) && r.name[$ - 1] != ' '
        && r.name.all!(ch => isAlphaNum(ch) || ch == ' ' || ch == '-' || ch == '_'), "name", "errorRoleName");
    c.text("description", r.description, 500);
    c.that(r.rights.length > 0, "rights", "errorRequired");
    c.enforce();
}

unittest {
    assert(covers([Scope.Display, Scope.Users], [Scope.Users]) && !covers([Scope.Users], [Scope.Roles]));
    assert(normalized([Scope.Findings, Scope.Findings]) == [Scope.Display, Scope.Findings]);
    assert(normalized([Scope.Audit]) == [Scope.Audit]);
    assert(builtInRoles[3].rights == allRights && builtInRoles[0].builtIn);
}
