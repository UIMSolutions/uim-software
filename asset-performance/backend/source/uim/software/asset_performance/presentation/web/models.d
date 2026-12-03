/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.web.models;

import std.algorithm.searching : canFind, endsWith;
import std.array : split;
import std.uni : toUpper;
import vibe.data.json : Json;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.presentation.web.i18n;

@safe:

/// Base path of the web UI.
enum uiBase = "/ui";

struct NavItem {
    string href;
    string label;
    string icon;
    string group;
    bool active;
}

/// Everything the application shell (layout.dt) needs on every page.
struct WebPage {
    string lang = "en";
    string title;
    string pretitle;
    /// Current request URI, used as `next` by the language switch.
    string uri;
    string userName;
    string displayName;
    string initials;
    string roles;
    bool localAccount;
    string csrf;
    string flashType;
    string flashText;
    string version_;
    NavItem[] nav;

    string t(string key) const { return translate(lang, key); }
    string t(Args...)(string key, Args args) const if (Args.length > 0) { return translate(lang, key, args); }
    string date(string iso) const { return formatDate(lang, iso); }
    string enumText(string value) const { return value.length ? translate(lang, "enum." ~ value) : ""; }
    bool isActive(string href) const { return uri == href; }
}

struct Cell {
    string text;
    /// tabler colour name (green, yellow, red, ...) when the value is shown as a badge.
    string badge;
    string href;
}

struct Header {
    string label;
    string href;
    /// "asc" / "desc" when the list is sorted by this column.
    string sorted;
}

struct Row {
    string id;
    string href;
    Cell[] cells;
}

struct PageLink {
    string label;
    string href;
    bool active;
    bool disabled;
}

struct ListView {
    string basePath;
    string set;
    string icon;
    string search;
    string status;
    string statusLabel;
    string sort;
    string[] statuses;
    Header[] headers;
    Row[] rows;
    size_t total;
    size_t from;
    size_t to;
    PageLink[] pages;
}

struct DetailField {
    string label;
    string text;
    string badge;
    string href;
    bool multiline;
}

struct DetailView {
    string id;
    string set;
    string icon;
    string basePath;
    DetailField[] general;
    DetailField[] admin;
}

/// Presentation metadata of a business entity.
struct EntityMeta {
    string set;
    string icon;
    string group;
    string[] columns;
    /// Field offered as status filter in the list ("" = none).
    string statusField;
}

EntityMeta metaOf(T)() {
    static if (is(T == Equipment))
        return EntityMeta(T.collection, "engine", "nav.masterData",
            ["name", "serialNumber", "status", "criticality", "nextMaintenanceDate"], "status");
    else static if (is(T == Model))
        return EntityMeta(T.collection, "box-model-2", "nav.masterData",
            ["name", "manufacturer", "category", "modelNumber", "isPublished"], "category");
    else static if (is(T == Location))
        return EntityMeta(T.collection, "map-pin", "nav.masterData",
            ["name", "locationType", "status", "building"], "status");
    else static if (is(T == Function))
        return EntityMeta(T.collection, "adjustments", "nav.reliability",
            ["name", "status", "operatingContext"], "status");
    else static if (is(T == FailureMode))
        return EntityMeta(T.collection, "alert-triangle", "nav.reliability",
            ["name", "severity", "category", "riskPriorityNumber", "riskClass"], "riskClass");
    else static if (is(T == Assessment))
        return EntityMeta(T.collection, "clipboard-check", "nav.reliability",
            ["name", "assessmentType", "status", "score", "nextReviewDate"], "status");
    else static if (is(T == Instruction))
        return EntityMeta(T.collection, "list-check", "nav.reliability",
            ["name", "instructionType", "priority", "effectiveDate"], "priority");
    else static if (is(T == Indicator))
        return EntityMeta(T.collection, "gauge", "nav.condition",
            ["name", "indicatorType", "value", "unit", "status", "measuredAt"], "status");
    else
        static assert(0, "No web metadata for " ~ T.stringof);
}

/// Fields holding enumeration values that are shown as coloured badges.
immutable string[] badgeFields = ["status", "criticality", "riskClass", "severity", "priority"];

/// Fields shown in the "administrative data" section instead of the general one.
immutable string[] adminFields = ["id", "tenantId", "createdBy", "createdAt", "modifiedBy", "modifiedAt"];

/// Long text fields rendered with preserved line breaks.
immutable string[] multilineFields = ["description", "steps", "safetyNotes", "cause", "effect", "detection",
    "mitigation", "performanceStandard", "failureDefinition", "operatingContext", "address", "requiredTools"];

/// Entity set a reference field points to ("" if none).
string referenceSet(string key) pure nothrow {
    switch (key) {
        case "modelId": return Model.collection;
        case "equipmentId": return Equipment.collection;
        case "locationId", "parentLocationId": return Location.collection;
        default: return "";
    }
}

/// tabler colour for an enumeration value.
string badgeColor(string value) pure nothrow {
    switch (value) {
        case "critical", "veryHigh", "high", "failed", "rejected", "decommissioned":
            return "red";
        case "warning", "medium", "major", "degraded", "inMaintenance", "underReview", "moderate":
            return "yellow";
        case "inProgress", "draft", "underConstruction", "reserved":
            return "blue";
        case "normal", "active", "operational", "approved", "completed", "low", "minor", "negligible":
            return "green";
        default:
            return "secondary";
    }
}

/// Display text of a JSON field value: enums translated, dates localized, booleans as Yes/No.
string displayValue(string lang, string key, Json v) @trusted {
    import std.array : join;
    import std.conv : to;
    final switch (v.type) {
        case Json.Type.undefined, Json.Type.null_: return "";
        case Json.Type.bool_: return translate(lang, v.get!bool ? "bool.true" : "bool.false");
        case Json.Type.int_: return v.get!long.to!string;
        case Json.Type.bigInt: return v.toString;
        case Json.Type.float_: return v.get!double.to!string;
        case Json.Type.array:
            string[] parts;
            foreach (e; v) parts ~= displayValue(lang, key, e);
            return parts.join(", ");
        case Json.Type.object: return v.toString;
        case Json.Type.string:
            auto s = v.get!string;
            if (s.length == 0) return "";
            if (isEnumField(key)) return translate(lang, "enum." ~ s);
            if (key.endsWith("Date") || key.endsWith("At")) return formatDate(lang, s);
            return s;
    }
}

/// True for fields whose values are enumeration member names.
bool isEnumField(string key) pure nothrow {
    return badgeFields.canFind(key) || ["category", "locationType", "assessmentType", "instructionType",
        "indicatorType"].canFind(key);
}

/// Up to two initials of a display name ("Jane Doe" -> "JD").
string initialsOf(string name) {
    string r;
    foreach (part; name.split) {
        if (part.length) r ~= part[0 .. 1].toUpper;
        if (r.length >= 2) break;
    }
    return r.length ? r : "?";
}

unittest {
    assert(initialsOf("Jane Doe") == "JD");
    assert(initialsOf("admin") == "A");
    assert(badgeColor("critical") == "red");
    assert(referenceSet("parentLocationId") == "locations");
    assert(displayValue("de", "status", Json("inMaintenance")) == "In Wartung");
    assert(displayValue("en", "status", Json("inMaintenance")) == "In maintenance");
    assert(displayValue("de", "nextMaintenanceDate", Json("2027-01-31")) == "31.01.2027");
    assert(displayValue("de", "isPublished", Json(true)) == "Ja");
}
