/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.dtos.metadata;

import std.traits : EnumMembers, FieldNameTuple, getUDAs, hasUDA, isFloatingPoint, isIntegral, isSomeString;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.ewm.domain;

@safe:

/// Self-describing metadata of an entity (field types, annotations, enum values).
/// Consumed by the Fiori frontend to build list reports / object pages and by the OpenAPI generator.
Json entityMetadata(T)() if (isEntity!T) {
    auto j = Json.emptyObject;
    j["entitySet"] = T.entitySet;
    j["entity"] = T.stringof;
    j["icon"] = T.icon;
    j["key"] = "id";
    j["path"] = "/api/v1/ewm/" ~ T.entitySet;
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

private template fieldIndex(T, string name) {
    enum fieldIndex = () {
        foreach (i, n; FieldNameTuple!T)
            if (n == name) return i;
        assert(0);
    }();
}

unittest {
    auto m = entityMetadata!PlanningArea();
    assert(m["entitySet"].get!string == "planning-areas");
    assert(m["path"].get!string == "/api/v1/ewm/planning-areas");
    bool sawCurrency, sawEnum;
    foreach (f; m["fields"].byValue) {
        if (f["name"].get!string == "currency") {
            sawCurrency = true;
            assert(f["length"].get!long == 3);
            assert(f["default"].get!string == "EUR");
        }
        if (f["name"].get!string == "timeBucket")
            sawEnum = f["default"].get!string == "month" && f["values"].length == 4;
    }
    assert(sawCurrency && sawEnum);

    auto d = entityMetadata!DemandPlan();
    bool sawRef;
    foreach (f; d["fields"].byValue)
        if (f["name"].get!string == "planningAreaId")
            sawRef = f["ref"].get!string == "planning-areas" && f["required"].get!bool;
    assert(sawRef);
}
