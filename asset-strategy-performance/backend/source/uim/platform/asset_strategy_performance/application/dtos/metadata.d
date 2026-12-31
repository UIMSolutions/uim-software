/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.dtos.metadata;

import std.traits : EnumMembers, FieldNameTuple, getUDAs, hasUDA, isFloatingPoint, isIntegral, isSomeString;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.dtos.entity_json : jsonName;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// Self-describing metadata of an entity (field types, annotations, enum values).
/// Consumed by the Fiori frontend to build list reports / object pages and by the OpenAPI generator.
Json entityMetadata(T)() if (isEntity!T) {
    auto j = Json.emptyObject;
    j["entitySet"] = T.entitySet;
    j["entity"] = T.stringof;
    j["icon"] = T.icon;
    j["key"] = "id";
    j["path"] = "/api/v1/asset-strategy-performance/" ~ T.entitySet;
    static if (__traits(hasMember, T, "status"))
        j["statusEnum"] = typeof(T.status).stringof;

    auto fields = Json.emptyArray;
    static foreach (name; FieldNameTuple!T) {{
        alias member = __traits(getMember, T, name);
        alias F = typeof(member);
        auto f = Json.emptyObject;
        f["name"] = jsonName(name);

        static if (is(F == enum)) {
            f["type"] = "enum";
            f["enum"] = F.stringof;
            auto values = Json.emptyArray;
            static foreach (m; EnumMembers!F)
                values ~= Json(jsonName(m.to!string));
            f["values"] = values;
            f["default"] = jsonName(T.init.tupleof[fieldIndex!(T, name)].to!string);
        } else static if (is(F == bool))
            f["type"] = "boolean";
        else static if (isIntegral!F)
            f["type"] = "integer";
        else static if (isFloatingPoint!F)
            f["type"] = "number";
        else static if (hasUDA!(member, DateValue))
            f["type"] = "date";
        else static if (hasUDA!(member, DateTimeValue))
            f["type"] = "datetime";
        else static if (hasUDA!(member, LongText))
            f["type"] = "text";
        else static if (hasUDA!(member, JsonText))
            f["type"] = "json";
        else
            f["type"] = "string";

        f["required"] = hasUDA!(member, Required);
        f["column"] = hasUDA!(member, Column);
        f["system"] = hasUDA!(member, System);
        static if (hasUDA!(member, Ref))
            f["ref"] = getUDAs!(member, Ref)[0].entitySet;
        static if (hasUDA!(member, Range)) {
            f["min"] = getUDAs!(member, Range)[0].min;
            f["max"] = getUDAs!(member, Range)[0].max;
        }
        static if (hasUDA!(member, Code))
            f["length"] = cast(long) getUDAs!(member, Code)[0].length;
        static if (isSomeString!F) {
            enum def = T.init.tupleof[fieldIndex!(T, name)];
            static if (def.length) f["default"] = def;
        }
        fields ~= f;
    }}
    j["fields"] = fields;
    return j;
}

/// Label of an object in value helps, search hits and reference columns: its object number (e.g. the equipment
/// number) or else its first mandatory column, followed by its name, title or description when it has one.
string objectLabel(Json meta, Json item) @trusted {
    string number, key;
    foreach (f; meta["fields"].byValue) {
        immutable name = text(f, "name");
        if (text(f, "type") != "string" || ("ref" in f) || !isTrue(f, "column"))
            continue;
        if (!number.length && name.length > 6 && name[$ - 6 .. $] == "Number")
            number = text(item, name);
        if (!key.length && isTrue(f, "required") && !isTrue(f, "system"))
            key = text(item, name);
    }
    auto primary = number.length ? number : key;
    if (!primary.length) primary = text(item, "id");
    string secondary;
    foreach (candidate; [number.length ? key : "", text(item, "name"), text(item, "title"), text(item, "description")])
        if (candidate.length && candidate != primary) {
            secondary = candidate;
            break;
        }
    if (secondary.length && secondary.length <= 60)
        return primary ~ " · " ~ secondary;
    return primary;
}

private string text(Json j, string key) @trusted {
    auto p = key in j;
    if (p is null || p.type == Json.Type.null_ || p.type == Json.Type.undefined) return "";
    return p.type == Json.Type.string ? p.get!string : p.toString;
}

private bool isTrue(Json j, string key) @trusted {
    auto p = key in j;
    return p !is null && p.type == Json.Type.bool_ && p.get!bool;
}

private template fieldIndex(T, string name) {
    enum fieldIndex = () {
        foreach (i, n; FieldNameTuple!T)
            if (n == name) return i;
        assert(0);
    }();
}

unittest {
    auto m = entityMetadata!FailureMode();
    assert(m["entitySet"].get!string == "failure-modes" && m["path"].get!string == "/api/v1/asset-strategy-performance/failure-modes");
    bool sawRef, sawEnum, sawRange;
    foreach (f; m["fields"].byValue) {
        if (f["name"].get!string == "equipmentId")
            sawRef = f["ref"].get!string == "equipment" && !f["required"].get!bool;
        if (f["name"].get!string == "status")
            sawEnum = f["default"].get!string == "identified" && f["values"].length == 6;
        if (f["name"].get!string == "severity")
            sawRange = f["type"].get!string == "integer" && f["max"].get!double == 10;
    }
    assert(sawRef && sawEnum && sawRange);

    // Labels: object number first, otherwise the required key column, otherwise the id.
    auto e = Json.emptyObject;
    e["id"] = "EQ-1"; e["equipmentNumber"] = "P-101"; e["name"] = "Feed pump";
    assert(objectLabel(entityMetadata!Equipment(), e) == "P-101 · Feed pump");
    auto l = Json.emptyObject;
    l["id"] = "FN-1"; l["name"] = "Deliver feed water";
    assert(objectLabel(entityMetadata!Function(), l) == "Deliver feed water");
    l["name"] = "";
    assert(objectLabel(entityMetadata!Function(), l) == "FN-1");
}
