/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import neko.services.mes.domain;

@safe:

/// View models handed to the Diet templates in views/. They hold display-ready strings only,
/// so the templates contain layout and no business logic.

/// Entry of the sidebar navigation.
struct NavItem {
    string href;
    string label;
    string icon;    /// tabler icon name (without the "ti-" prefix)
    string group;
    bool active;
}

/// Resolves an i18n key of the web UI: (key, fallback, placeholder values) → text.
alias Translator = string delegate(string key, string fallback, const(string)[] args) @safe;

/// Data every page shares: shell, user menu, navigation, CSRF token, flash message, translations.
struct WebPage {
    string title;
    string pretitle;
    string lang = "en";
    string userName;
    string displayName;
    string initials;
    string roles;
    bool canEdit;
    bool canApprove;
    bool canAdmin;
    string csrf;
    string flashType;   /// tabler alert color: success, danger, warning, info
    string flashText;
    NavItem[] nav;
    Translator tr;
    string theme = "auto";      /// light, dark or auto (follows the operating system)
    string currentUrl = "/ui/"; /// request URI, target of the language switch and other round trips
    string search;              /// text of the global search field
    HelpTopic[] helpTopics;     /// contextual help of the right sidebar

    bool authenticated() const {
        return userName.length > 0;
    }

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by mes.js from the OS preference).
    string themeAttribute() const {
        return theme == "light" || theme == "dark" ? theme : null;
    }

    /// Text of a ui key ("ui.save") with {0}, {1}, … placeholders.
    string t(string key, const(string)[] args...) {
        return tr !is null ? tr(key, key, args.dup) : key;
    }

    /// Text of a key or the fallback when no catalog has it.
    string label(string key, string fallback) {
        return tr !is null ? tr(key, fallback, null) : fallback;
    }

    /// Label of a field ("plannedQuantity" → "Planned Quantity" / "Planmenge").
    string field(string name) {
        return label("field." ~ name, humanize(name));
    }

    /// Label of an enumeration value ("inProcess" → "In Process" / "In Bearbeitung").
    string value(string v) {
        return v.length ? label("value." ~ v, humanize(v)) : v;
    }

    /// Label of an entity set ("production-orders" → "Production Orders" / "Fertigungsaufträge").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("production-orders" → "Production Order").
    string entityOne(string entitySet) {
        return label("entity." ~ entitySet ~ ".one", singularOf(humanize(entitySet)));
    }
}

/// Key/label pair of a value help (select options for @Ref fields).
struct Option {
    string value;
    string label;
}

/// Column of a list report.
struct ColumnView {
    string name;
    string label;
    string type;
    string refSet;
}

/// One table cell.
struct CellView {
    string text;
    string badge;   /// tabler color when the cell is rendered as a status badge
    string href;
}

/// One table row.
struct RowView {
    string id;
    string href;
    CellView[] cells;
}

/// Sort link of a column header.
struct SortLink {
    string label;
    string href;
    string indicator;   /// "asc", "desc" or ""
}

/// Page link of the pager.
struct PageLink {
    string label;
    string href;
    bool active;
    bool disabled;
}

/// List report (table, search, status filter, pager).
struct ListView {
    string entitySet;
    string label;
    string icon;
    string basePath;
    string search;
    string status;
    string[] statuses;
    SortLink[] headers;
    RowView[] rows;
    PageLink[] pages;
    size_t total;
    size_t from;
    size_t to;
}

/// Input field of an object page.
struct FieldView {
    string name;
    string label;
    string type;        /// string, text, integer, number, boolean, date, datetime, enum, ref, json
    string value;
    bool required;
    bool readonly;
    string[] values;    /// enum values
    Option[] options;   /// ref value help
    string min;
    string max;
    string maxLength;
    string error;
}

/// Object page (create / change form).
struct FormView {
    string entitySet;
    string label;
    string icon;
    string basePath;
    string id;
    string action;
    bool isNew;
    bool editable;
    string heading;
    string status;
    string statusColor;
    FieldView[] fields;
    FieldView[] systemFields;
    string[] errors;
}

/// KPI tile of the dashboard.
struct TileView {
    string label;
    string icon;
    string href;
    long total;
    StatusCount[] byStatus;
}

struct StatusCount {
    string status;
    string label;
    long count;
    string color;
}

/// Alert counter of the dashboard.
struct AlertView {
    string label;
    string icon;
    long count;
    string color;
    string href;
}

/// Production order due, with its completion readiness.
struct OrderView {
    string href;
    string number;
    string material;
    string date;
    string status;
    string statusColor;
    string priority;
    string priorityColor;
    string quantity;          /// "confirmed / planned unit"
    long confirmedPercent;
    bool ready;
    string blockers;
}

/// OEE of one work center today.
struct WorkCenterOee {
    string href;
    string code;
    string name;
    string status;
    string statusColor;
    long availability;
    long performance;
    long quality;
    long oee;
}

/// Overview page.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    OrderView[] orders;
    WorkCenterOee[] workCenters;
    long oee;
    long availability;
    long performance;
    long quality;
    long firstPassYield;
    string yieldToday;
    string scrapToday;
    long confirmationsToday;
    long ordersInProcess;
    long ordersCompletedToday;
    string downtimeMinutes;
    string generatedAt;
}

/// Help topic (title and paragraphs).
struct HelpTopic {
    string id;
    string icon;
    string title;
    string[] paragraphs;
}

/// Notifications of the top bar: the overview alerts that currently have a count.
struct NotificationsView {
    AlertView[] items;
    long total;
}

/// One hit of the global search.
struct SearchHit {
    string href;
    string label;
    string status;
    string statusColor;
}

/// Hits of the global search in one entity set.
struct SearchGroup {
    string label;
    string icon;
    string moreHref;   /// list report filtered by the search text
    size_t total;
    SearchHit[] hits;
}

/// Global search results page.
struct SearchView {
    string query;
    SearchGroup[] groups;
    size_t total;
}

/// Profile page of the signed-in user.
struct ProfileView {
    bool localUser;        /// false: the identity comes from an external provider (no local record)
    string userName;
    string displayName;
    string email;
    string language;
    string[] roles;        /// localized role names
    string[] scopes;       /// localized authorization names
    string lastLoginAt;
    string passwordChangedAt;
    string createdAt;
    string[] errors;
    string[string] fieldErrors;
}

/// Settings page (language, theme).
struct SettingsView {
    string language;       /// "" = browser language
    string theme;
}

/// Help topics (ids of help.<id>.*) that explain a page of the web UI ("" = overview).
immutable string[][string] contextHelp;

shared static this() {
    contextHelp = [
        "": ["gettingStarted", "oee"],
        "work-centers": ["masterData", "oee"],
        "materials": ["masterData"],
        "production-orders": ["orders", "completion"],
        "operations": ["execution", "confirmations"],
        "production-confirmations": ["confirmations"],
        "material-consumptions": ["confirmations", "traceability"],
        "downtime-events": ["downtime", "oee"],
        "quality-inspections": ["quality"],
        "nonconformances": ["quality", "completion"],
        "batches": ["traceability"],
        "search": ["gettingStarted"],
        "profile": ["roles"],
        "settings": ["gettingStarted"],
    ];
}

/// All help topics: id and tabler icon, in the order of the help page.
static immutable string[2][] helpTopicIndex = [
    ["gettingStarted", "rocket"], ["roles", "shield-lock"], ["masterData", "building-factory-2"],
    ["orders", "clipboard-list"], ["execution", "route"], ["confirmations", "circle-check"],
    ["downtime", "clock-pause"], ["quality", "microscope"], ["traceability", "tag"],
    ["completion", "flag-check"], ["oee", "gauge"], ["api", "api"],
];

/// Builds a localized help topic (paragraphs help.<id>.p1, p2, … until the first missing one).
HelpTopic helpTopic(ref WebPage page, string id) {
    HelpTopic h;
    h.id = id;
    h.icon = "help-circle";
    foreach (t; helpTopicIndex)
        if (t[0] == id) h.icon = t[1];
    h.title = page.t("help." ~ id ~ ".title");
    foreach (i; 1 .. 10) {
        auto text = page.label("help." ~ id ~ ".p" ~ i.to!string, "");
        if (!text.length) break;
        h.paragraphs ~= text;
    }
    return h;
}

/// First path segment below /ui ("/ui/production-orders/PO1" → "production-orders", "/ui/" → "").
string pageKey(string path) pure {
    enum prefix = "/ui/";
    if (path.length <= prefix.length || path[0 .. prefix.length] != prefix)
        return "";
    auto rest = path[prefix.length .. $];
    foreach (i, ch; rest)
        if (ch == '/') return rest[0 .. i];
    return rest;
}

/// URL with one query parameter set (or removed when value is empty); other parameters are kept.
string withQueryParam(string uri, string name, string value) {
    import std.string : indexOf;
    import vibe.textfilter.urlencode : urlEncode;
    auto q = uri.indexOf('?');
    string path = q >= 0 ? uri[0 .. q] : uri;
    string[] parts;
    if (q >= 0)
        foreach (p; uri[q + 1 .. $].split("&"))
            if (p.length && p != name && !(p.length > name.length && p[0 .. name.length + 1] == name ~ "="))
                parts ~= p;
    if (value.length)
        parts ~= name ~ "=" ~ urlEncode(value);
    return path ~ (parts.length ? "?" ~ parts.join("&") : "");
}

// ----------------------------------------------------------------------------------------------------------------
// Display helpers
// ----------------------------------------------------------------------------------------------------------------

/// "plannedQuantity" → "Planned Quantity", "work-centers" → "Work Centers".
string humanize(string name) pure {
    auto r = appender!string;
    bool upperNext = true;
    foreach (i, char ch; name) {
        if (ch == '-' || ch == '_') {
            r.put(' ');
            upperNext = true;
            continue;
        }
        if (i > 0 && isUpper(ch) && !isUpper(name[i - 1]))
            r.put(' ');
        r.put(upperNext ? toUpper(ch) : ch);
        upperNext = false;
    }
    auto s = r.data;
    // "Id" suffix of reference fields reads better without it: "Work Center Id" → "Work Center".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://factory": return "building-factory-2";
    case "sap-icon://product": return "package";
    case "sap-icon://documents": return "clipboard-list";
    case "sap-icon://process": return "route";
    case "sap-icon://accept": return "circle-check";
    case "sap-icon://move": return "arrows-transfer-down";
    case "sap-icon://tag": return "tag";
    case "sap-icon://inspection": return "microscope";
    case "sap-icon://quality-issue": return "alert-triangle";
    case "sap-icon://lateness": return "clock-pause";
    default: return "file";
    }
}

/// Navigation group (i18n key suffix "group.<key>") of an entity set.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "work-centers", "materials": return "masterData";
    case "quality-inspections", "nonconformances", "batches", "material-consumptions": return "quality";
    default: return "execution";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "active", "released", "completed", "posted", "accepted", "closed":
        return "green";
    case "blocked", "cancelled", "rejected", "retired", "discontinued", "reversed", "critical":
        return "red";
    case "onHold", "qualityHold", "maintenance", "inInspection", "underReview", "open", "major", "urgent":
        return "orange";
    case "created", "queued", "planned", "recorded", "high":
        return "blue";
    case "inProcess", "dispositioned":
        return "cyan";
    default:
        return "secondary";
    }
}

/// "Production Orders" → "Production Order", "Batches" → "Batch", "Work Centers" → "Work Center".
string singularOf(string label) pure {
    if (label.length > 3 && label[$ - 3 .. $] == "ies") return label[0 .. $ - 3] ~ "y";
    if (label.length > 4 && label[$ - 4 .. $] == "ches") return label[0 .. $ - 2];
    if (label.length > 1 && label[$ - 1] == 's') return label[0 .. $ - 1];
    return label;
}

/// Initials of a display name for the avatar.
string initialsOf(string displayName) pure {
    string r;
    foreach (part; displayName.split(" "))
        if (part.length && r.length < 2)
            r ~= toUpper(part[0]);
    return r.length ? r : "?";
}

/// Display text of a JSON field value.
string jsonText(Json v) @trusted {
    final switch (v.type) {
    case Json.Type.undefined, Json.Type.null_:
        return "";
    case Json.Type.string:
        return v.get!string;
    case Json.Type.bool_:
        return v.get!bool ? "true" : "false";
    case Json.Type.int_, Json.Type.bigInt:
        return v.to!string;
    case Json.Type.float_:
        return formatNumber(v.get!double);
    case Json.Type.array, Json.Type.object:
        return v.toString;
    }
}

/// Number without trailing zeros: 12 → "12", 12.5 → "12.5".
string formatNumber(double d) pure {
    if (d == cast(long) d)
        return (cast(long) d).to!string;
    auto s = format("%.3f", d);
    while (s.length && s[$ - 1] == '0') s = s[0 .. $ - 1];
    return s;
}

unittest {
    assert(humanize("plannedQuantity") == "Planned Quantity");
    assert(humanize("work-centers") == "Work Centers");
    assert(humanize("workCenterId") == "Work Center");
    assert(statusColor("released") == "green");
    assert(initialsOf("Production Supervisor") == "PS");
    assert(singularOf("Batches") == "Batch" && singularOf("Quality Inspections") == "Quality Inspection");
    assert(singularOf("Downtime Events") == "Downtime Event");
    WebPage page;
    assert(page.field("plannedQuantity") == "Planned Quantity" && page.t("ui.save") == "ui.save");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(tablerIcon("sap-icon://factory") == "building-factory-2");
    assert(pageKey("/ui/production-orders/PO1") == "production-orders" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(withQueryParam("/ui/batches?search=x&lang=en", "lang", "de") == "/ui/batches?search=x&lang=de");
    assert(withQueryParam("/ui/batches?lang=en", "lang", "") == "/ui/batches");
    assert(contextHelp["production-orders"][0] == "orders");
}
