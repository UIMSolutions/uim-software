module uim.platform.cve.presentation.rest.json_mapper;

import std.algorithm.searching : canFind;
import std.string : chomp, strip;
import std.traits : FieldNameTuple;
import vibe.data.json : Json;
import uim.platform.cve.domain;

@safe:

/// Converts a record to JSON (enums by their code, "version_" as "version").
Json toJson(T)(const T record) {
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
    return j;
}

/// Copies the allowed JSON members into the record. Members that are missing stay unchanged, wrong types are
/// field errors. Clients can never set derived or administrative fields, because those are not allowed.
void readInto(T)(Json j, ref T record, const string[] allowed) {
    if (j.type != Json.Type.object) throw invalid(FieldError("", "errorValue"));
    Checks c;
    static foreach (name; FieldNameTuple!T) {{
        enum key = name.chomp("_");
        alias F = typeof(__traits(getMember, T.init, name));
        if (allowed.canFind(key))
            if (auto p = key in j) {
                static if (is(F == enum)) {
                    F value;
                    immutable ok = p.type == Json.Type.string && tryParse(p.get!string, value);
                    if (ok) __traits(getMember, record, name) = value;
                } else static if (is(F == string)) {
                    immutable ok = p.type == Json.Type.string;
                    if (ok) __traits(getMember, record, name) = p.get!string.strip;
                } else static if (is(F == bool)) {
                    immutable ok = p.type == Json.Type.bool_;
                    if (ok) __traits(getMember, record, name) = p.get!bool;
                } else static if (is(F == long)) {
                    immutable ok = p.type == Json.Type.int_;
                    if (ok) __traits(getMember, record, name) = p.get!long;
                } else static if (is(F == double)) {
                    immutable ok = p.type == Json.Type.float_ || p.type == Json.Type.int_;
                    if (ok) __traits(getMember, record, name) = p.type == Json.Type.int_ ? p.get!long : p.get!double;
                } else static if (is(F == Scope[])) {
                    Scope[] value;
                    bool ok = p.type == Json.Type.array;
                    if (ok) foreach (s; (*p).byValue) {
                        Scope right;
                        ok = ok && s.type == Json.Type.string && tryParse(s.get!string, right);
                        value ~= right;
                    }
                    if (ok) __traits(getMember, record, name) = value;
                } else static assert(false, "unsupported field type " ~ F.stringof);
                c.that(ok, key, "errorValue");
            }
    }}
    c.enforce();
}

unittest {
    Vulnerability v;
    v.id = "1";
    v.version_ = 3;
    v.severity = Severity.high;
    auto j = toJson(v);
    assert(j["version"].get!long == 3 && j["severity"].get!string == "high" && j["status"].get!string == "new");

    // mass assignment: only allowed members are taken over
    Vulnerability w;
    readInto(Json(["title": Json(" x "), "severity": Json("critical"), "id": Json("9")]), w, ["title"]);
    assert(w.title == "x" && w.severity == Severity.none && w.id == "");

    bool rejected;
    try readInto(Json(["title": Json(5)]), w, ["title"]); catch (CveException) rejected = true;
    assert(rejected);
}
