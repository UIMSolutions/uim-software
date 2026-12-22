/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.dtos.entity_json;

import std.array : split;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import std.traits : FieldNameTuple, hasUDA, isFloatingPoint, isIntegral, isSomeString;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// Reflective mapping between plain structs (entities, users) and JSON documents.
/// Used for HTTP payloads (DTO) as well as for persistence records, so field names are the contract.

/// JSON name of a field. A trailing underscore only avoids a D keyword: `version_` is "version" in JSON.
string jsonName(string field) pure nothrow {
    return field.length > 1 && field[$ - 1] == '_' ? field[0 .. $ - 1] : field;
}

/// Encodes all fields of a struct.
Json toJson(T)(const ref T value) if (is(T == struct)) {
    auto j = Json.emptyObject;
    static foreach (name; FieldNameTuple!T)
        j[jsonName(name)] = encodeValue(__traits(getMember, value, name));
    return j;
}

/// Applies the fields present in \`source\` to \`target\`.
/// With includeSystem = false, fields annotated @System are ignored (client payloads).
/// Returns type errors per field; valid fields are applied anyway.
FieldError[] applyJson(T)(ref T target, Json source, bool includeSystem = false) if (is(T == struct)) {
    if (source.type != Json.Type.object)
        return [FieldError("", "validation.object")];

    FieldError[] errors;
    static foreach (name; FieldNameTuple!T) {{
        enum isSystemField = hasUDA!(__traits(getMember, T, name), System);
        if (includeSystem || !isSystemField) {
            auto p = jsonName(name) in source;
            if (p !is null && p.type != Json.Type.undefined) {
                if (!decodeValue(*p, __traits(getMember, target, name)))
                    errors ~= FieldError(jsonName(name), "validation.type");
            }
        }
    }}
    return errors;
}

/// Decodes a stored record (all fields, lenient).
T fromRecord(T)(Json record) if (is(T == struct)) {
    T value;
    applyJson(value, record, true);
    return value;
}

/// Names of the fields present in a client payload that map to writable fields.
string[] writableFieldsIn(T)(Json source) {
    string[] names;
    if (source.type != Json.Type.object) return names;
    static foreach (name; FieldNameTuple!T) {{
        static if (!hasUDA!(__traits(getMember, T, name), System)) {
            auto p = jsonName(name) in source;
            if (p !is null && p.type != Json.Type.undefined)
                names ~= jsonName(name);
        }
    }}
    return names;
}

/// Lower-cased concatenation of all string and enum fields (full-text search).
string searchText(T)(const ref T value) {
    string text;
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        static if (isSomeString!F || is(F == enum))
            text ~= __traits(getMember, value, name).to!string.toLower ~ "\x1f";
    }}
    return text;
}

/// String representation of a field (filters).
string fieldText(T)(const ref T value, string field) {
    switch (field) {
        static foreach (name; FieldNameTuple!T) {
    case jsonName(name):
            static if (is(typeof(__traits(getMember, T, name)) == enum))
                return jsonName(__traits(getMember, value, name).to!string);
            else
                return __traits(getMember, value, name).to!string;
        }
    default:
        return null;
    }
}

/// True if T has a field with that name.
bool hasField(T)(string field) pure nothrow {
    switch (field) {
        static foreach (name; FieldNameTuple!T) {
    case jsonName(name):
            return true;
        }
    default:
        return false;
    }
}

/// Three-way comparison of a field of two values (sorting).
int compareField(T)(const ref T a, const ref T b, string field) {
    switch (field) {
        static foreach (name; FieldNameTuple!T) {
    case jsonName(name): {
            auto x = __traits(getMember, a, name);
            auto y = __traits(getMember, b, name);
            static if (is(typeof(x) : const(string)[]) && !isSomeString!(typeof(x)))
                return cast(int) x.length - cast(int) y.length;
            else
                return x < y ? -1 : (x > y ? 1 : 0);
        }
        }
    default:
        return 0;
    }
}

private Json encodeValue(F)(const F value) {
    static if (is(F == enum))
        return Json(jsonName(value.to!string));
    else static if (isSomeString!F)
        return Json(value.to!string);
    else static if (is(F == bool))
        return Json(value);
    else static if (isIntegral!F)
        return Json(cast(long) value);
    else static if (isFloatingPoint!F)
        return Json(cast(double) value);
    else static if (is(F : const(string)[])) {
        auto a = Json.emptyArray;
        foreach (s; value) a ~= Json(s);
        return a;
    } else
        static assert(0, "Unsupported field type " ~ F.stringof);
}

private bool decodeValue(F)(Json j, ref F target) {
    if (j.type == Json.Type.null_) {
        target = F.init;
        return true;
    }
    try {
        static if (is(F == enum)) {
            if (j.type != Json.Type.string) return false;
            auto s = j.get!string.strip;
            if (s.length == 0) { target = F.init; return true; }
            return tryEnum(s, target);
        } else static if (isSomeString!F) {
            switch (j.type) {
            case Json.Type.string: target = j.get!string; return true;
            case Json.Type.int_: target = j.get!long.to!string; return true;
            case Json.Type.float_: target = j.get!double.to!string; return true;
            case Json.Type.bool_: target = j.get!bool ? "true" : "false"; return true;
            default: return false;
            }
        } else static if (is(F == bool)) {
            switch (j.type) {
            case Json.Type.bool_: target = j.get!bool; return true;
            case Json.Type.int_: target = j.get!long != 0; return true;
            case Json.Type.string:
                auto s = j.get!string.strip.toLower;
                if (s == "true" || s == "1" || s == "yes") { target = true; return true; }
                if (s == "false" || s == "0" || s == "no" || s == "") { target = false; return true; }
                return false;
            default: return false;
            }
        } else static if (isIntegral!F) {
            switch (j.type) {
            case Json.Type.int_: target = j.get!long.to!F; return true;
            case Json.Type.float_:
                auto d = j.get!double;
                if (d != cast(long) d) return false;
                target = (cast(long) d).to!F;
                return true;
            case Json.Type.string:
                auto s = j.get!string.strip;
                target = s.length ? s.to!F : F.init;
                return true;
            default: return false;
            }
        } else static if (isFloatingPoint!F) {
            switch (j.type) {
            case Json.Type.int_: target = cast(F) j.get!long; return true;
            case Json.Type.float_: target = cast(F) j.get!double; return true;
            case Json.Type.string:
                auto s = j.get!string.strip;
                target = s.length ? s.to!F : F.init;
                return true;
            default: return false;
            }
        } else static if (is(F == string[])) {
            string[] values;
            if (j.type == Json.Type.array) {
                foreach (item; j.byValue) {
                    if (item.type != Json.Type.string) return false;
                    values ~= item.get!string;
                }
            } else if (j.type == Json.Type.string) {
                foreach (part; j.get!string.split(","))
                    if (part.strip.length) values ~= part.strip;
            } else return false;
            target = values;
            return true;
        } else
            static assert(0, "Unsupported field type " ~ F.stringof);
    } catch (ConvException) {
        return false;
    }
}

unittest {
    import vibe.data.json : parseJsonString;

    FailureMode t;
    auto errors = applyJson(t, parseJsonString(`{"id":"X","equipmentId":"EQ-1","overdue":true,
        "status":"Mitigation Planned","category":"wear","name":3.5,"decidedBy":"x","riskPriorityNumber":999}`));
    assert(t.id == "" && !t.overdue && t.decidedBy == "" && t.riskPriorityNumber == 0);  // system fields ignored
    assert(t.equipmentId == "EQ-1");
    assert(t.status == FailureModeStatus.mitigationPlanned && t.category == FailureCategory.wear);
    assert(errors.length == 0 && t.name == "3.5");              // numbers are converted to strings
    auto j = toJson(t);
    assert(j["status"].get!string == "mitigationPlanned");
    assert(fromRecord!FailureMode(j) == t);
    assert(applyJson(t, parseJsonString(`{"category":"gremlins"}`)).length == 1);

    // numbers are accepted as numbers and as strings
    Indicator b;
    assert(applyJson(b, parseJsonString(`{"currentValue":"12.5"}`)).length == 0 && b.currentValue == 12.5);
    assert(applyJson(b, parseJsonString(`{"currentValue":"hot"}`)).length == 1);

    // a D keyword is spelled without the underscore in JSON
    static struct Versioned {
        string version_;
        string name;
        ReleaseStatus status;
    }
    Versioned m;
    applyJson(m, parseJsonString(`{"version":"2.1"}`));
    assert(m.version_ == "2.1" && toJson(m)["version"].get!string == "2.1" && hasField!Versioned("version"));

    m.status = ReleaseStatus.inReview;
    m.name = "draft_";                                          // only enum values, never texts
    assert(toJson(m)["status"].get!string == "inReview" && toJson(m)["name"].get!string == "draft_");
    assert(fieldText(m, "status") == "inReview" && fieldText(m, "name") == "draft_");

    User u;
    applyJson(u, parseJsonString(`{"roles":"Viewer, Technician"}`), true);
    assert(u.roles == ["Viewer", "Technician"]);
    assert(fromRecord!User(toJson(u)).roles == u.roles);
}
