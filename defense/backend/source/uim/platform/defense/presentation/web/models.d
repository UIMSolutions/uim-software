/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.web.models;

import std.array : appender, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.defense.infrastructure.configuration.i18n : MessageCatalogs;

@safe:

/// View models handed to the Diet templates in views/. They hold display-ready, already translated
/// strings, so the templates contain layout and no business logic.

/// Translator of one request: page.t("key") or page.t("key", "arg0", …) in the templates.
struct Translator {
    MessageCatalogs catalogs;   // not const: keeps WebPage assignable
    string lang = "en";

    string opCall(string key, const(string)[] args...) const {
        return catalogs is null ? key : catalogs.text(lang, key, args);
    }

    /// Text of a key, or `otherwise` when no catalog has it.
    /// True if the text exists in the language of the request (otherwise the English one is shown).
    bool translated(string key) const {
        return catalogs !is null && catalogs.translated(lang, key);
    }

    string or(string key, string otherwise) const {
        return catalogs is null ? otherwise : catalogs.textOr(lang, key, otherwise);
    }

    /// "Planned Start" / "Geplanter Beginn" for the field plannedStart.
    string field(string name) const {
        return or("field." ~ name, humanize(name));
    }

    /// Translated value of an enumeration, e.g. enumValue("MissionStatus", "inOperation").
    string enumValue(string enumName, string value) const {
        return or("enum." ~ enumName ~ "." ~ value, humanize(value));
    }

    /// Plural title of an entity set ("Mission Plans" / "Einsatzpläne").
    string entityTitle(string entitySet) const {
        return or("entity." ~ entitySet ~ ".title", humanize(entitySet));
    }

    string entitySingular(string entitySet) const {
        return or("entity." ~ entitySet ~ ".singular", entityTitle(entitySet));
    }
}

/// Entry of the left sidebar navigation.
struct NavItem {
    string href;
    string label;
    string icon;    /// tabler icon name (without the "ti-" prefix)
    string group;
    bool active;
}

/// Key/label pair (select options, language menu).
struct Option {
    string value;
    string label;
}

/// Data every page shares: shell, sidebars, user menu, navigation, CSRF token, flash message.
struct WebPage {
    Translator t;
    string title;
    string pretitle;
    string lang = "en";
    Option[] languages;
    string currentPath = "/ui/";   /// target of the language switch
    string userName;
    string displayName;
    string initials;
    string[] roles;
    string scopes;                 /// translated, comma-separated
    string sessionExpires;
    bool canEdit;
    bool canApprove;
    bool canAdmin;
    bool localLogin;               /// passwords are managed here (not by XSUAA)
    string csrf;
    string flashType;              /// tabler alert color: success, danger, warning, info
    string flashText;
    NavItem[] nav;
    bool leftCollapsed;            /// left navigation reduced to icons (cookie ui.left)
    bool rightCollapsed;           /// right side panel hidden (cookie ui.right)
    bool mustChangePassword;       /// navigation is hidden until the initial password is replaced
    string helpTopic = "gettingStarted";  /// context help shown in the right side panel

    bool authenticated() const {
        return userName.length > 0;
    }

    /// Link that switches the language and returns to the current page.
    string languageHref(string code) const {
        return "/ui/lang/" ~ code ~ "?next=" ~ urlEncode(currentPath);
    }

    /// CSS classes of the .page element (sidebar states).
    string pageClasses() const {
        string cls = "page";
        if (leftCollapsed) cls ~= " sidebar-left-collapsed";
        if (rightCollapsed) cls ~= " sidebar-right-collapsed";
        return cls;
    }
}

/// Column of a list report.
struct ColumnView {
    string name;
    string label;
    string type;
    string refSet;
    string enumName;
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
    Option[] statuses;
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
    string display;     /// read-only display text (translated enum value, formatted date-time)
    bool required;
    bool readonly;
    Option[] options;   /// enum values or ref value help
    string min;
    string max;
    string maxLength;
    string error;
}

/// Object page (create / change form).
struct FormView {
    string entitySet;
    string label;
    string singular;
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

/// KPI card of the overview.
struct TileView {
    string label;
    string description;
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

/// Group of KPI cards (operations, logistics and finance).
struct TileGroup {
    string label;
    TileView[] tiles;
}

/// Alert counter (overview and right side panel).
struct AlertView {
    string text;
    string icon;
    long count;
    string color;
    string href;
}

/// Overview page.
struct DashboardView {
    string welcome;
    AlertView[] alerts;
    TileGroup[] groups;
    string generatedAt;
}

/// Change password page.
struct PasswordView {
    string rules;
    string[string] errors;   /// per field: currentPassword, newPassword, repeatPassword
    string[] messages;       /// errors without a field
}

/// Row of the user list and data of the user form.
struct UserView {
    string id;
    string href;
    string username;
    string displayName;
    string initials;
    string email;
    string language = "en";
    string[] roles;
    bool active = true;
    bool locked;
    bool mustChangePassword = true;
    string state;        /// translated
    string stateColor;
    string lastLogin;

    bool hasRole(string role) const {
        import std.algorithm.searching : canFind;
        return roles.canFind(role);
    }
}

/// User administration: list.
struct UsersView {
    UserView[] users;
}

/// User administration: create / change form.
struct UserFormView {
    UserView user;
    bool isNew;
    bool isSelf;
    string action;
    string rules;
    Option[] roles;          /// role name and description
    string[] errors;
    string[string] fieldErrors;
}

/// Entry of the help navigation.
struct HelpTopic {
    string id;
    string title;
    string group;
    string href;
    bool active;
}

/// Help page.
struct HelpView {
    HelpTopic[] topics;
    string id;
    string title;
    string body;   /// trusted HTML from the embedded catalogs
    bool englishOnly;   /// no translation in the language of the request
    HelpTopic previous;
    HelpTopic next;
}

// ----------------------------------------------------------------------------------------------------------------
// Display helpers
// ----------------------------------------------------------------------------------------------------------------

/// "plannedStart" → "Planned Start", "maintenance-tasks" → "Maintenance Tasks" (fallback for untranslated keys).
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
    // "Contingent Id" reads better without the suffix.
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://flag": return "flag";
    case "sap-icon://physical-activity": return "run";
    case "sap-icon://group": return "users-group";
    case "sap-icon://status-positive": return "shield-check";
    case "sap-icon://shipping-status": return "truck";
    case "sap-icon://wrench": return "tool";
    case "sap-icon://money-bills": return "cash";
    case "sap-icon://synchronize": return "refresh";
    default: return "file";
    }
}

/// Catalog key of the navigation group of an entity set (as in the Fiori launchpad).
string navGroupKey(string entitySet) pure {
    switch (entitySet) {
    case "missions", "exercises", "contingents", "readiness": return "launchpad.group.operations";
    default: return "launchpad.group.logistics";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "ready", "completed", "available", "approved", "executed", "synced", "high":
        return "green";
    case "critical", "failed", "conflict", "disconnected", "urgent":
        return "red";
    case "cancelled":
        return "secondary";
    case "preparing", "deploying", "inOperation", "redeploying", "syncing", "running", "deployed", "executing",
        "inProgress", "maintenance", "low", "pending":
        return "orange";
    case "planned", "scheduled", "requested", "medium":
        return "blue";
    default:
        return "secondary";
    }
}

/// Initials of a display name for the avatar.
string initialsOf(string displayName) pure {
    import std.range.primitives : front;
    import std.uni : toUpper;

    string r;
    size_t count;
    foreach (part; displayName.split(" "))
        if (part.length && count < 2)
            r ~= toUpper(part.front).to!string, count++;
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

/// "2026-12-03T14:05:00Z" → "2026-12-03 14:05".
string formatDateTime(string iso) pure {
    return iso.length >= 16 && iso[10] == 'T' ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
}

unittest {
    assert(humanize("plannedStart") == "Planned Start");
    assert(humanize("maintenance-tasks") == "Maintenance Tasks");
    assert(humanize("contingentId") == "Contingent");
    assert(statusColor("critical") == "red" && statusColor("completed") == "green");
    assert(initialsOf("Mission Planner") == "MP");
    assert(initialsOf("özlem Šimek") == "ÖŠ" && initialsOf("") == "?");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(tablerIcon("sap-icon://flag") == "flag");
    assert(navGroupKey("readiness") == "launchpad.group.operations");
    assert(formatDateTime("2026-12-03T14:05:00Z") == "2026-12-03 14:05");

    auto t = Translator(new MessageCatalogs, "de");
    assert(t.entityTitle("missions") == "Einsatzpläne");
    assert(t.enumValue("MissionStatus", "inOperation") == "Im Einsatz");
    assert(t.field("plannedStart") == "Geplanter Beginn");
    assert(t.field("someNewField") == "Some New Field");
    assert(t("list.showing", "1", "25", "40") == "1–25 von 40");
}
