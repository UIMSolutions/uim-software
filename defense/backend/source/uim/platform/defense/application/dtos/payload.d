/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.dtos.payload;

import vibe.data.json : Json;

@safe:

/// Lenient access to the members of a JSON payload: a missing or wrongly typed member gives the fallback.
string textOf(Json payload, string key, string fallback = "") {
    if (payload.type != Json.Type.object) return fallback;
    auto p = key in payload;
    return p !is null && p.type == Json.Type.string ? p.get!string : fallback;
}

/// ditto
bool flagOf(Json payload, string key, bool fallback) {
    if (payload.type != Json.Type.object) return fallback;
    auto p = key in payload;
    return p !is null && p.type == Json.Type.bool_ ? p.get!bool : fallback;
}

/// List of strings, given as an array or comma-separated. Empty elements are dropped.
string[] listOf(Json payload, string key) {
    import std.array : split;
    import std.string : strip;

    string[] values;
    if (payload.type != Json.Type.object) return values;
    auto p = key in payload;
    if (p is null) return values;
    if (p.type == Json.Type.array) {
        foreach (v; (*p).byValue) if (v.type == Json.Type.string && v.get!string.length) values ~= v.get!string;
    } else if (p.type == Json.Type.string) {
        foreach (v; p.get!string.split(",")) if (v.strip.length) values ~= v.strip;
    }
    return values;
}
