/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.dtos.metadata;

import std.traits : EnumMembers, FieldNameTuple, getUDAs, hasUDA, isFloatingPoint, isIntegral, isSomeString;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.bw.domain;

@safe:

/// Self-describing metadata of an entity (field types, annotations, enum values).
/// Consumed by the Fiori frontend to build list reports / object pages and by the OpenAPI generator.
Json entityMetadata(T)() if (isEntity!T) {
    auto j = Json.emptyObject;
    j["entitySet"] = T.entitySet;
    j["entity"] = T.stringof;
    j["icon"] = T.icon;
    j["key"] = "id";
    j["path"] = "/api/v1/bw/" ~ T.entitySet;
    static if (__traits(hasMember, T, "status"))
        j["statusEnum"] = typeof(T.status).stringof;
    j["editScope"] = editScopeOf!T.to!string;   // scope that creates / changes / deletes objects of the set
    j["versioned"] = __traits(hasMember, T, "activatedAt");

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

/// Label of an object in value helps, search hits and reference columns: its document number (e.g. the run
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
    auto m = entityMetadata!InfoObject();
    assert(m["entitySet"].get!string == "info-objects");
    assert(m["path"].get!string == "/api/v1/bw/info-objects");
    bool sawKey, sawEnum, sawRef;
    foreach (f; m["fields"].byValue) {
        if (f["name"].get!string == "technicalName")
            sawKey = f["required"].get!bool && f["column"].get!bool;
        if (f["name"].get!string == "status")
            sawEnum = f["default"].get!string == "draft" && f["values"].length == 4;
        if (f["name"].get!string == "infoAreaId")
            sawRef = f["ref"].get!string == "info-areas" && !f["required"].get!bool;
    }
    assert(sawKey && sawEnum && sawRef);

    // Labels: run number first, otherwise the required key column (technical name) with the name, otherwise the id.
    auto v = Json.emptyObject;
    v["id"] = "IO-1"; v["technicalName"] = "0CUSTOMER"; v["name"] = "Customer";
    assert(objectLabel(m, v) == "0CUSTOMER · Customer");
    auto r = entityMetadata!RunLog();
    auto g = Json.emptyObject;
    g["id"] = "RUN-1"; g["runNumber"] = "RUN-000001"; g["objectName"] = "ZPC_SALES";
    assert(objectLabel(r, g) == "RUN-000001");
    g["runNumber"] = "";
    assert(objectLabel(r, g) == "RUN-1");
}
