/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.services.roles;

import std.algorithm.searching : all, canFind;
import std.ascii : isAlpha, isAlphaNum;
import std.conv : ConvException, to;
import std.string : toLower;
import std.traits : EnumMembers;
import std.utf : byCodeUnit;
import uim.platform.defense.domain.entities.role : RoleDefinition;
import uim.platform.defense.domain.enumerations.security;

@safe:

/// The fixed roles, as role definitions.
RoleDefinition[] builtInRoles() {
    RoleDefinition[] roles;
    static foreach (r; EnumMembers!Role) {{
        RoleDefinition d;
        d.name = r.to!string;
        foreach (s; scopesOf(r)) d.scopes ~= s.to!string;
        roles ~= d;
    }}
    return roles;
}

/// True for the name of a built-in role in any spelling ("viewer" would be mistaken for "Viewer").
bool isBuiltInRole(string name) {
    auto wanted = name.toLower;
    static foreach (r; EnumMembers!Role)
        if (r.to!string.toLower == wanted) return true;
    return false;
}

/// 2 to 40 letters (a-z), digits, hyphens and underscores, starting with a letter.
bool isRoleName(string name) pure {
    return name.length >= 2 && name.length <= 40 && isAlpha(name[0])
        && name.byCodeUnit.all!(ch => isAlphaNum(ch) || ch == '-' || ch == '_');
}

/// Parses scope names; unknown ones are collected in `unknown`. Without Display the other rights could not
/// be used, so it is always included. The result has the order of the enumeration and no duplicates.
Scope[] parseScopes(const(string)[] names, ref string[] unknown) {
    foreach (name; names) {
        try name.to!Scope;
        catch (ConvException) unknown ~= name;
    }
    Scope[] result;
    static foreach (s; EnumMembers!Scope)
        if (s == Scope.Display || names.canFind(s.to!string)) result ~= s;
    return result;
}

unittest {
    assert(builtInRoles().length == 4);
    assert(isBuiltInRole("viewer") && !isBuiltInRole("Auditor"));
    assert(isRoleName("Logistics-Lead_2"));
    assert(!isRoleName("2nd") && !isRoleName("a") && !isRoleName("a b") && !isRoleName("<b>") && !isRoleName(""));
    string[] unknown;
    assert(parseScopes(["Approve", "Root", "Approve"], unknown) == [Scope.Display, Scope.Approve]);
    assert(unknown == ["Root"]);
}
