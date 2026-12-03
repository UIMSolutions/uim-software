/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.services.query;

import std.algorithm : filter, sort, min;
import std.array : array;
import std.conv : to, ConvException;
import std.string : toLower, indexOf;
import std.traits : FieldNameTuple;
import uim.software.asset_performance.application.dtos;

@safe:

/// External (JSON) name of a struct field: trailing underscore removed (version_ -> version).
string fieldKey(string name) pure nothrow {
    return name.length > 1 && name[$ - 1] == '_' ? name[0 .. $ - 1] : name;
}

/// String value of a named field, or null when T has no such field.
string fieldText(T)(in T item, string key) {
    static foreach (name; FieldNameTuple!T) {{
        static if (name != "passwordHash")
            if (fieldKey(name) == key) return to!string(__traits(getMember, item, name));
    }}
    return null;
}

/// In-memory search, filter, sort and paging for repository results.
PagedResult!T applyQuery(T)(T[] items, in QueryOptions o) {
    T[] result = items;
    if (o.search.length) {
        immutable needle = o.search.toLower;
        result = result.filter!(i => matchesSearch(i, needle)).array;
    }
    foreach (key, value; o.filters) {
        immutable v = value.toLower;
        result = result.filter!(i => fieldText(i, key).toLower == v).array;
    }
    if (o.orderBy.length) {
        immutable key = o.orderBy, desc = o.descending;
        // Copy before sorting so repository-owned arrays are not reordered.
        result = result.dup;
        result.sort!((a, b) => desc ? less(fieldText(b, key), fieldText(a, key)) : less(fieldText(a, key), fieldText(b, key)));
    }
    PagedResult!T page;
    page.total = result.length;
    immutable from = min(o.skip, result.length);
    immutable to_ = o.top == 0 ? result.length : min(from + o.top, result.length);
    page.items = result[from .. to_];
    return page;
}

private bool matchesSearch(T)(in T item, string needle) {
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        static if (is(F : const(char)[]) && name != "passwordHash" && name != "tenantId")
            if (__traits(getMember, item, name).toLower.indexOf(needle) >= 0) return true;
    }}
    return false;
}

private bool less(string a, string b) {
    double x, y;
    if (num(a, x) && num(b, y)) return x < y;
    return a.toLower < b.toLower;
}

private bool num(string s, out double v) {
    if (s.length == 0) return false;
    try { v = s.to!double; return true; } catch (ConvException) { return false; }
}
