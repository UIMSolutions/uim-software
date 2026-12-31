/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import uim.platform.eam.domain;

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
    string tenant;              /// name (or key) of the signed-in user's tenant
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

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by eam.js from the OS preference).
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

    /// Label of a field ("plannedHours" → "Planned Hours" / "Geplante Stunden").
    string field(string name) {
        return label("field." ~ name, humanize(name));
    }

    /// Label of an enumeration value ("inMaintenance" → "In Maintenance" / "In Instandhaltung").
    string value(string v) {
        return v.length ? label("value." ~ v, humanize(v)) : v;
    }

    /// Label of an entity set ("maintenance-orders" → "Maintenance Orders" / "Instandhaltungsaufträge").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("maintenance-orders" → "Maintenance Order").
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

/// Open maintenance order due next.
struct OrderDueView {
    string href;
    string number;
    string name;
    string equipment;
    string workCenter;
    string date;
    string orderType;
    string priority;
    string priorityColor;
    string status;
    string statusColor;
    string hours;
    bool overdue;
}

/// Preventive maintenance plan due next.
struct PlanDueView {
    string href;
    string number;
    string name;
    string cycle;             /// "3 Months"
    string date;
    bool due;
    bool overdue;
}

/// Overview page.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    OrderDueView[] orders;
    PlanDueView[] plans;
    long openOrders;
    string backlogHours;      /// "124.5 h"
    string backlogDays;       /// "3.2"
    long openNotifications;
    long plannedShare;        /// percent of planned (non-repair) orders
    long availability;        /// percent of equipment in operation that is not down
    string mttrHours;
    long completedThisMonth;
    string costYtd;           /// "12,345.00 EUR · 900.00 USD"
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

/// Row of the user administration.
struct UserRowView {
    string href;
    string username;
    string displayName;
    string email;
    string[] roles;
    string status;         /// active, inactive, locked
    string statusColor;
    string lastLoginAt;
}

/// Role offered in the user form.
struct RoleChoice {
    string name;
    string label;
    string scopes;
    bool checked;
    bool disabled;         /// PlatformAdministrator, unless the administrator is one
}

/// Create / change form of a user.
struct UserFormView {
    string id;
    string action;
    bool isNew;
    bool self;             /// the signed-in user (cannot deactivate or delete themselves)
    bool readOnly;         /// a platform administrator's account, seen by someone who is not one
    string username;
    string displayName;
    string email;
    string language;
    bool active = true;
    bool locked;
    string lockedUntil;
    string lastLoginAt;
    string createdAt;
    string createdBy;
    RoleChoice[] roles;
    string[] errors;
    string[string] fieldErrors;
}

struct AuditRowView {
    string timestamp;
    string actor;
    string action;
    string target;
    bool success;
    string detail;
}

/// Security audit log.
struct AuditView {
    string search;
    AuditRowView[] rows;
}

/// Help topics (ids of help.<id>.*) that explain a page of the web UI ("" = overview).
immutable string[][string] contextHelp;

shared static this() {
    contextHelp = [
        "": ["gettingStarted", "notifications"],
        "functional-locations": ["technicalObjects"],
        "equipment": ["technicalObjects", "spareParts"],
        "work-centers": ["technicalObjects", "orders"],
        "material-boms": ["spareParts"],
        "maintenance-notifications": ["notificationsProcess", "orders"],
        "maintenance-orders": ["orders", "approvals"],
        "maintenance-plans": ["preventive"],
        "maintenance-items": ["preventive"],
        "search": ["notifications"],
        "notifications": ["notifications"],
        "profile": ["roles"],
        "settings": ["gettingStarted"],
        "admin": ["roles", "tenants"],
    ];
}

/// All help topics: id and tabler icon, in the order of the help page.
static immutable string[2][] helpTopicIndex = [
    ["gettingStarted", "rocket"], ["roles", "shield-lock"], ["tenants", "building-community"],
    ["technicalObjects", "building-factory-2"], ["spareParts", "hierarchy-2"], ["notificationsProcess", "alert-triangle"],
    ["orders", "tool"], ["approvals", "checklist"], ["preventive", "calendar-repeat"], ["notifications", "bell"],
    ["api", "api"],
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

/// First path segment below /ui ("/ui/maintenance-orders/MO1" → "maintenance-orders", "/ui/" → "").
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

/// "plannedHours" → "Planned Hours", "work-centers" → "Work Centers".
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
    // "Id" suffix of reference fields reads better without it: "Equipment Id" → "Equipment".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://functional-location": return "building-factory-2";
    case "sap-icon://machine": return "engine";
    case "sap-icon://group": return "users-group";
    case "sap-icon://tree": return "hierarchy-2";
    case "sap-icon://message-warning": return "alert-triangle";
    case "sap-icon://wrench": return "tool";
    case "sap-icon://appointment-2": return "calendar-repeat";
    case "sap-icon://task": return "list-check";
    case "sap-icon://lateness": return "calendar-due";
    case "sap-icon://alert": return "alert-octagon";
    case "sap-icon://approvals": return "checklist";
    case "sap-icon://complete": return "circle-check";
    case "sap-icon://past": return "shield-x";
    default: return "file";
    }
}

/// Navigation group (i18n key suffix "group.<key>") of an entity set.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "maintenance-notifications", "maintenance-orders": return "execution";
    case "maintenance-plans", "maintenance-items": return "preventive";
    default: return "technicalObjects";
    }
}

/// Tabler color of a status (or priority) value.
string statusColor(string status) pure {
    switch (status) {
    case "active", "released", "completed", "closed":
        return "green";
    case "decommissioned", "cancelled", "veryHigh", "suspended":
        return "red";
    case "outstanding", "inMaintenance", "high", "postponed", "underConstruction":
        return "orange";
    case "created", "inProcess", "medium", "reserved":
        return "blue";
    case "inProgress", "inStorage":
        return "cyan";
    default:
        return "secondary";
    }
}

/// "Maintenance Orders" → "Maintenance Order", "Batches" → "Batch", "Material Boms" → "Material Bom".
string singularOf(string label) pure {
    if (label.length > 3 && label[$ - 3 .. $] == "ies") return label[0 .. $ - 3] ~ "y";
    if (label.length > 4 && label[$ - 4 .. $] == "ches") return label[0 .. $ - 2];
    if (label.length > 1 && label[$ - 1] == 's') return label[0 .. $ - 1];
    return label;
}

/// Initials of a display name for the avatar ("Émile Zola" → "ÉZ", "山田 太郎" → "山太").
string initialsOf(string displayName) pure {
    import std.range.primitives : front;
    import std.uni : toUpper;
    string r;
    size_t n;
    foreach (part; displayName.split(" "))
        if (part.length && n < 2) {
            r ~= toUpper(part.front);
            n++;
        }
    return n ? r : "?";
}

/// "2026-12-08T09:30:00Z" → "2026-12-08 09:30"; "" → "—".
string displayTime(string iso) pure {
    if (!iso.length) return "—";
    return iso.length >= 16 ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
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

/// Amount with two decimals and thousands separators: 12345.5 → "12,345.50".
string formatAmount(double d) pure {
    auto s = format("%.2f", d < 0 ? -d : d);
    auto integral = s[0 .. $ - 3];
    string grouped;
    foreach (i, ch; integral) {
        if (i > 0 && (integral.length - i) % 3 == 0) grouped ~= ",";
        grouped ~= ch;
    }
    return (d < 0 ? "-" : "") ~ grouped ~ s[$ - 3 .. $];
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
    assert(humanize("plannedHours") == "Planned Hours");
    assert(humanize("work-centers") == "Work Centers");
    assert(humanize("equipmentId") == "Equipment");
    assert(statusColor("released") == "green" && statusColor("veryHigh") == "red");
    assert(initialsOf("Maintenance Supervisor") == "MS" && initialsOf("émile zola") == "ÉZ" && initialsOf("山田 太郎") == "山太");
    assert(displayTime("2026-12-08T09:30:00Z") == "2026-12-08 09:30" && displayTime("") == "—");
    assert(singularOf("Maintenance Orders") == "Maintenance Order" && singularOf("Functional Locations") == "Functional Location");
    assert(singularOf("Batches") == "Batch");
    WebPage page;
    assert(page.field("plannedHours") == "Planned Hours" && page.t("ui.save") == "ui.save");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(formatAmount(12345.5) == "12,345.50" && formatAmount(999) == "999.00" && formatAmount(-1000) == "-1,000.00");
    assert(tablerIcon("sap-icon://machine") == "engine" && tablerIcon("sap-icon://wrench") == "tool");
    assert(navGroup("maintenance-orders") == "execution" && navGroup("equipment") == "technicalObjects");
    assert(pageKey("/ui/maintenance-orders/MO1") == "maintenance-orders" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(withQueryParam("/ui/equipment?search=x&lang=en", "lang", "de") == "/ui/equipment?search=x&lang=de");
    assert(withQueryParam("/ui/equipment?lang=en", "lang", "") == "/ui/equipment");
    assert(contextHelp["maintenance-orders"][0] == "orders");
}
