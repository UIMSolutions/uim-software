module uim.platform.cve.persistence.mappers;

import std.string : chomp;
import std.traits : FieldNameTuple;
import vibe.data.json : Json, parseJsonString;
import uim.platform.cve.domain;

@safe:

/// Stored form of a record: a JSON object with enums by their code and "version_" as "version".
string toDocument(T)(const T record) {
    auto j = Json.emptyObject;
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T.init, name));
        static if (is(F == enum)) j[name.chomp("_")] = code(__traits(getMember, record, name));
        else static if (is(F == Scope[])) {
            auto list = Json.emptyArray;
            foreach (s; __traits(getMember, record, name)) list ~= Json(code(s));
            j[name] = list;
        } else j[name.chomp("_")] = __traits(getMember, record, name);
    }}
    return j.toString;
}

/// Members that are missing keep their default, so that records written by an older version stay readable.
T fromDocument(T)(string document) {
    auto j = parseJsonString(document);
    T record;
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T.init, name));
        if (auto p = name.chomp("_") in j) {
            static if (is(F == enum)) {
                F value;
                if (!tryParse(p.get!string, value))
                    throw new Exception("unknown " ~ name ~ " in " ~ T.stringof ~ ": " ~ p.get!string);
                __traits(getMember, record, name) = value;
            } else static if (is(F == Scope[])) {
                // A right that no longer exists is dropped: it must never prevent the start.
                foreach (s; (*p).byValue) {
                    Scope right;
                    if (tryParse(s.get!string, right)) __traits(getMember, record, name) ~= right;
                }
            } else __traits(getMember, record, name) = p.to!F;
        }
    }}
    return record;
}

unittest {
    Vulnerability v;
    v.id = "1";
    v.version_ = 3;
    v.cvssScore = 10;
    v.severity = Severity.high;
    assert(fromDocument!Vulnerability(toDocument(v)) == v);

    RoleDefinition r;
    r.name = "Größe 日本";
    r.rights = [Scope.Display, Scope.Roles];
    assert(fromDocument!RoleDefinition(toDocument(r)) == r);
    assert(fromDocument!RoleDefinition(`{"name":"x","rights":["Display","Gone"]}`).rights == [Scope.Display]);
}
