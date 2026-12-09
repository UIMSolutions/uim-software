/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.dtos.metadata;

import std.traits : EnumMembers, FieldNameTuple, getUDAs, hasUDA, isFloatingPoint, isIntegral, isSomeString;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.eam.domain;

@safe:

/// Self-describing metadata of an entity (field types, annotations, enum values).
/// Consumed by the Fiori frontend to build list reports / object pages and by the OpenAPI generator.
Json entityMetadata(T)() if (isEntity!T) {
    auto j = Json.emptyObject;
    j["entitySet"] = T.entitySet;
    j["entity"] = T.stringof;
    j["icon"] = T.icon;
    j["key"] = "id";
    j["path"] = "/api/v1/eam/" ~ T.entitySet;
    static if (__traits(hasMember, T, "status"))
        j["statusEnum"] = typeof(T.status).stringof;

    auto fields = Json.emptyArray;
    static foreach (name; FieldNameTuple!T) {{
        alias member = __traits(getMember, T, name);
        alias F = typeof(member);
        auto f = Json.emptyObject;
        f["name"] = name;

        static if (is(F == enum)) {
            f["type"] = "enum";
            f["enum"] = F.stringof;
            auto values = Json.emptyArray;
            static foreach (m; EnumMembers!F)
                values ~= Json(m.to!string);
            f["values"] = values;
            f["default"] = T.init.tupleof[fieldIndex!(T, name)].to!string;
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

/// Label of an object in value helps, search hits and reference columns: its first mandatory column
/// (e.g. the order number), followed by its name or description when it has one.
string objectLabel(Json meta, Json item) @trusted {
    string primary;
    foreach (f; meta["fields"].byValue) {
        if (isTrue(f, "required") && isTrue(f, "column") && !isTrue(f, "system") && text(f, "type") == "string"
                && !("ref" in f) && text(f, "name") != "name") {
            primary = text(item, text(f, "name"));
            if (primary.length) break;
        }
    }
    // Document numbers are optional (derived when empty): fall back to the first filled "...Number" column.
    if (!primary.length)
        foreach (f; meta["fields"].byValue) {
            immutable name = text(f, "name");
            if (isTrue(f, "column") && text(f, "type") == "string" && name.length > 6
                    && name[$ - 6 .. $] == "Number" && !("ref" in f)) {
                primary = text(item, name);
                if (primary.length) break;
            }
        }
    string secondary;
    foreach (key; ["name", "description"])
        if (key in item) {
            secondary = text(item, key);
            if (secondary.length) break;
        }
    if (!primary.length) primary = text(item, "id");
    if (secondary.length && secondary != primary && secondary.length <= 60)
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
    auto m = entityMetadata!Equipment();
    assert(m["entitySet"].get!string == "equipment");
    assert(m["path"].get!string == "/api/v1/eam/equipment");
    bool sawKey, sawEnum, sawRef;
    foreach (f; m["fields"].byValue) {
        if (f["name"].get!string == "equipmentNumber")
            sawKey = f["required"].get!bool;
        if (f["name"].get!string == "status")
            sawEnum = f["default"].get!string == "active" && f["values"].length == 6;
        if (f["name"].get!string == "functionalLocationId")
            sawRef = f["ref"].get!string == "functional-locations" && !f["required"].get!bool;
    }
    assert(sawKey && sawEnum && sawRef);

    // Labels: required key column first, otherwise the (derived) document number, otherwise the id.
    auto e = Json.emptyObject;
    e["id"] = "EQ-1"; e["equipmentNumber"] = "10000101"; e["name"] = "Feed pump";
    assert(objectLabel(m, e) == "10000101 · Feed pump");
    auto t = entityMetadata!MaintenanceOrder();
    auto o = Json.emptyObject;
    o["id"] = "MO-1"; o["orderNumber"] = "4000001"; o["name"] = "Repair";
    assert(objectLabel(t, o) == "4000001 · Repair");
    o["orderNumber"] = "";
    assert(objectLabel(t, o) == "MO-1 · Repair");
}
