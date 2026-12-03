/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.serialization.json_mapper;

import std.algorithm.searching : canFind;
import std.array : split;
import std.conv : to, ConvException;
import std.string : strip, toLower;
import std.traits : EnumMembers, FieldNameTuple, isIntegral, isFloatingPoint, isSomeString;
import vibe.data.json;
import uim.software.asset_performance.application.services.query : fieldKey;

@safe:

/// Reflection-based struct <-> JSON mapping shared by persistence and presentation.
/// Field `version_` maps to key "version"; enums are written as their member names.
Json toJson(T)(in T value, in string[] exclude = null) if (is(T == struct)) {
    auto j = Json.emptyObject;
    static foreach (name; FieldNameTuple!T) {{
        enum key = fieldKey(name);
        if (!exclude.canFind(key)) j[key] = valueToJson(__traits(getMember, value, name));
    }}
    return j;
}

Json toJsonArray(T)(in T[] values, in string[] exclude = null) {
    auto a = Json.emptyArray;
    foreach (ref v; values) a ~= toJson(v, exclude);
    return a;
}

/// Overlays the keys present in `j` onto `base`. Unknown keys are ignored; keys listed in
/// `readOnly` are skipped. Conversion problems are reported as "field:type" in `errors`.
T fromJson(T)(Json j, T base, ref string[] errors, in string[] readOnly = null) if (is(T == struct)) {
    if (j.type != Json.Type.object) {
        errors ~= "body:object";
        return base;
    }
    static foreach (name; FieldNameTuple!T) {{
        enum key = fieldKey(name);
        auto v = key in j;
        if (v !is null && !readOnly.canFind(key)) {
            if (!assign(__traits(getMember, base, name), *v)) errors ~= key ~ ":type";
        }
    }}
    return base;
}

/// Lenient variant for trusted sources (stored documents).
T fromJson(T)(Json j) if (is(T == struct)) {
    string[] ignored;
    return fromJson!T(j, T.init, ignored);
}

Json valueToJson(V)(in V v) {
    static if (is(V == enum)) return Json(v.to!string);
    else static if (is(V == bool)) return Json(v);
    else static if (isIntegral!V) return Json(cast(long) v);
    else static if (isFloatingPoint!V) return Json(cast(double) v);
    else static if (isSomeString!V) return Json(v.to!string);
    else static if (is(V : E[], E)) {
        auto a = Json.emptyArray;
        foreach (e; v) a ~= valueToJson(e);
        return a;
    } else static assert(0, "Unsupported field type " ~ V.stringof);
}

bool assign(V)(ref V target, Json v) @trusted {
    if (v.type == Json.Type.null_ || v.type == Json.Type.undefined) {
        target = V.init;
        return true;
    }
    try {
        static if (is(V == enum)) {
            if (v.type != Json.Type.string) return false;
            immutable s = v.get!string.strip.toLower;
            static foreach (m; EnumMembers!V)
                if (s == m.to!string.toLower) { target = m; return true; }
            return false;
        } else static if (is(V == bool)) {
            if (v.type == Json.Type.bool_) { target = v.get!bool; return true; }
            if (v.type == Json.Type.string) {
                immutable s = v.get!string.toLower;
                if (s == "true" || s == "1" || s == "yes") { target = true; return true; }
                if (s == "false" || s == "0" || s == "no" || s == "") { target = false; return true; }
            }
            return false;
        } else static if (isIntegral!V) {
            if (v.type == Json.Type.int_) { target = v.get!long.to!V; return true; }
            if (v.type == Json.Type.float_) { target = (cast(long) v.get!double).to!V; return true; }
            if (v.type == Json.Type.string) {
                immutable s = v.get!string.strip;
                target = s.length ? s.to!double.to!long.to!V : V.init;
                return true;
            }
            return false;
        } else static if (isFloatingPoint!V) {
            if (v.type == Json.Type.int_) { target = v.get!long; return true; }
            if (v.type == Json.Type.float_) { target = v.get!double; return true; }
            if (v.type == Json.Type.string) { target = v.get!string.strip.to!V; return true; }
            return false;
        } else static if (isSomeString!V) {
            switch (v.type) {
                case Json.Type.string: target = v.get!string; return true;
                case Json.Type.int_: target = v.get!long.to!string; return true;
                case Json.Type.bigInt: target = v.toString; return true;
                case Json.Type.float_: target = v.get!double.to!string; return true;
                case Json.Type.bool_: target = v.get!bool ? "true" : "false"; return true;
                default: return false;
            }
        } else static if (is(V : E[], E) && isSomeString!E) {
            V result;
            if (v.type == Json.Type.array) {
                foreach (item; v) if (item.type == Json.Type.string) result ~= item.get!string;
            } else if (v.type == Json.Type.string) {
                foreach (part; v.get!string.split(",")) if (part.strip.length) result ~= part.strip;
            } else return false;
            target = result;
            return true;
        } else static assert(0, "Unsupported field type " ~ V.stringof);
    } catch (ConvException) {
        return false;
    } catch (Exception) {
        return false;
    }
}
