/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.presentation.web.models;

import std.algorithm.searching : canFind, endsWith, startsWith;
import std.array : join, split;
import std.conv : to;
import std.format : format;
import std.string : indexOf;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.ps.domain;

@safe:

/// View models handed to the Diet templates in views/. They hold display-ready values, so the templates contain
/// layout and no business logic.

/// Entry of the navigation.
struct NavItem {
    string href;
    string label;
    string icon;    /// tabler icon name (without the "ti-" prefix)
    string group;
    bool active;
}

/// Resolves an i18n key: (key, fallback, placeholder values) → text.
alias Translator = string delegate(string key, string fallback, const(string)[] args) @safe;

/// Data every page shares: shell, user menu, navigation, CSRF token, one-shot message, translations.
struct WebPage {
    string title;
    string pretitle;
    string lang = "en";
    string userName;
    string displayName;
    string initials;
    string roles;
    string tenant;
    bool administrates;             /// Admin or TenantAdmin: link to the administration in the Fiori app
    string csrf;
    string flashType;               /// tabler alert color: success, danger, warning, info
    string flashText;
    NavItem[] nav;
    Translator tr;
    string theme = "auto";
    string currentUrl = "/ui/";     /// target of the language switch
    string search;                  /// text of the central search field
    long unread;                    /// unread notifications
    bool home;                      /// the launchpad: active entry of the navigation
    HelpTopic[] helpTopics;         /// help for this page in the right sidebar

    bool authenticated() const {
        return userName.length > 0;
    }

    /// Value of data-bs-theme; null for "auto" (set by ps.js from the operating system).
    string themeAttribute() const {
        return theme == "light" || theme == "dark" ? theme : null;
    }

    /// Text of a key with {0}, {1}, … placeholders.
    string t(string key, const(string)[] args...) {
        return tr !is null ? tr(key, key, args.dup) : key;
    }

    /// Text of a key, or the fallback when no catalog has it.
    string label(string key, string fallback) {
        return tr !is null ? tr(key, fallback, null) : fallback;
    }

    string field(string name) {
        return label("field." ~ name, name);
    }

    /// Text of an enumeration value, e.g. value("ProjectStatus", "released").
    string value(string enumeration, string v) {
        return v.length ? label("enum." ~ enumeration ~ "." ~ v, v) : v;
    }

    /// Plural and singular name of an entity set.
    string entity(string entitySet) {
        return label("entity." ~ entitySet ~ ".title", entitySet);
    }

    string entityOne(string entitySet) {
        return label("entity." ~ entitySet ~ ".singular", entitySet);
    }

    /// Built-in roles are translated, custom ones shown as entered.
    string role(string name) {
        return label("roleName." ~ name, name);
    }

    string yesNo(bool v) {
        return t(v ? "common.yes" : "common.no");
    }

    string date(string iso) const {
        return formatDate(iso, lang);
    }

    string time(string iso) const {
        return formatTime(iso, lang);
    }

    string amount(double v) const {
        return formatNumber(v, lang, 2, 2);
    }

    string number(double v) const {
        return formatNumber(v, lang, 0, 3);
    }

    string percent(double v) const {
        return formatNumber(v, lang, 0, 1) ~ " %";
    }
}

/// State of one web request.
struct WebRequest {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string lang = "en";
    WebPage page;
}

/// Entry of a value help.
struct Option {
    string value;
    string label;
}

struct CellView {
    string text;
    string badge;       /// tabler color when the cell is a status
    string href;
    bool numeric;
}

struct RowView {
    string id;
    string href;
    CellView[] cells;
}

struct SortLink {
    string label;
    string href;
    string indicator;   /// "asc", "desc" or ""
    bool numeric;
}

struct PageLink {
    string label;
    string href;
    bool active;
    bool disabled;
}

/// Field filter of a deep link ("Overdue: Yes"), removable in the list.
struct FilterView {
    string name;
    string value;
    string label;
    string removeHref;
}

struct ListView {
    string entitySet;
    string label;
    string icon;
    string basePath;
    string createHref;  /// "" without the scope to create
    string search;
    string status;
    Option[] statuses;
    SortLink[] headers;
    RowView[] rows;
    PageLink[] pages;
    size_t total;
    size_t from;
    size_t to;
    FilterView[] filters;
}

/// Field of an object page.
struct FieldView {
    string name;
    string label;
    string type;        /// string, text, integer, number, boolean, date, datetime, enum, ref, json
    string value;       /// value of the input (ISO dates, decimal point)
    string original;    /// value the user saw, sent along so that only real changes are saved
    string display;     /// value of a read-only field, formatted for the language
    string href;        /// referenced object of a read-only field
    bool required;
    bool readonly;
    Option[] options;   /// enumeration values or value help
    string min;         /// null: no limit
    string max;
    string maxLength;
    string error;
    string hint;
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
    string notice;              /// why the object cannot be changed
    FieldView[] fields;
    FieldView[] systemFields;
    string[] errors;
    bool canDelete;
    NavItem[] links;            /// related pages and lists
}

struct AlertView {
    string text;
    string icon;
    string color;
    string href;
}

struct KpiView {
    string label;
    string value;
    string note;
    string href;
    bool critical;
}

struct FinanceView {
    string currency;
    string projects;
    string budget;
    string planned;
    string actual;
    string committed;
    string usage;
    long percent;
    string color;
}

/// Line of a launchpad list: pending decision, project at risk, next milestone.
struct LineView {
    string href;
    string title;
    string subtitle;
    string note;
    string badge;
    string badgeColor;
}

struct TileView {
    string label;
    string description;
    string icon;
    string href;
    long total;
}

struct DashboardView {
    AlertView[] alerts;
    KpiView[] kpis;
    FinanceView[] finances;
    LineView[] decisions;
    LineView[] hotspots;
    LineView[] milestones;
    TileView[] tiles;
    string generatedAt;
}

/// Line of the project structure.
struct StructureRow {
    string href;
    string icon;
    string kind;
    string number;
    string name;
    long depth;
    string status;
    string statusColor;
    string start;
    string finish;
    bool overdue;
    long percent;
    string progress;
    string plannedCost;
    string actualCost;
}

struct StructureView {
    string projectHref;
    string costsHref;
    string addElementHref;      /// "" when the project cannot be changed
    string addActivityHref;
    string currency;
    StructureRow[] rows;
}

struct CostRow {
    string href;
    string label;
    string[] amounts;
    string status;
    string statusColor;
}

struct CostsView {
    string projectHref;
    string structureHref;
    string currency;
    string[2][] figures;        /// label and amount
    string usage;
    long percent;
    string health;
    string healthColor;
    CostRow[] categories;
    CostRow[] budgets;
}

/// Help topic; the body is markup from the catalogs compiled into the service.
struct HelpTopic {
    string id;
    string icon;
    string title;
    string body_;
}

struct NotificationRow {
    string id;
    string title;
    string time;
    string actor;
    string icon;
    string color;
    bool read;
    bool opens;                 /// an object page exists
}

struct NotificationsView {
    NotificationRow[] items;
    AlertView[] attention;
    long unread;
}

struct SearchHit {
    string href;
    string label;
    string status;
    string statusColor;
}

struct SearchGroup {
    string label;
    string icon;
    string moreHref;
    size_t total;
    SearchHit[] hits;
}

struct SearchView {
    string query;
    SearchGroup[] groups;
    size_t total;
}

struct ProfileView {
    bool localUser;             /// false: identity of an external provider
    string userName;
    string displayName;
    string email;
    string language;
    string[] roles;
    string[2][] scopes;         /// name and explanation
    string lastLoginAt;
    string passwordChangedAt;
    string[] errors;
    string[string] fieldErrors;
}

struct SettingsView {
    string language;            /// "" = browser language
    string theme;
}

// ----------------------------------------------------------------------------------------------------------------
// Help
// ----------------------------------------------------------------------------------------------------------------

/// Help topics (id, tabler icon) in the order of the help page.
static immutable string[2][] helpTopicIndex = [
    ["gettingStarted", "rocket"], ["launchpad", "layout-dashboard"], ["projects", "briefcase"], ["structure", "sitemap"],
    ["activities", "checklist"], ["milestones", "flag"], ["costs", "coins"], ["budgets", "wallet"],
    ["listReport", "list-search"], ["objectPage", "forms"], ["search", "search"], ["notifications", "bell"],
    ["profile", "user-circle"], ["roles", "shield-lock"], ["tenancy", "building"], ["api", "api"],
];

/// Help topics that explain a page (first path segment below /ui, and whether it shows one object).
string[] helpTopicsOf(string pageKey, bool objectPage) pure {
    immutable general = objectPage ? "objectPage" : "listReport";
    switch (pageKey) {
    case "": return ["launchpad", "gettingStarted"];
    case "projects": return ["projects", "structure", general];
    case "wbs-elements": return ["structure", general];
    case "network-activities": return ["activities", general];
    case "milestones", "costs", "budgets": return [pageKey, general];
    case "search", "notifications": return [pageKey];
    case "profile": return ["profile", "roles"];
    case "settings": return ["profile"];
    default: return ["gettingStarted"];
    }
}

/// Texts of several topics.
HelpTopic[] helpTopics(ref WebPage page, const string[] ids) {
    HelpTopic[] result;
    foreach (id; ids)
        foreach (t; helpTopicIndex)
            if (t[0] == id) result ~= helpTopic(page, t[0], t[1]);
    return result;
}

/// Topic with the text of the web interface (ui.help.<id>.body) or else the one shared with the Fiori app.
HelpTopic helpTopic(ref WebPage page, string id, string icon) {
    return HelpTopic(id, icon, page.t("help." ~ id ~ ".title"),
        page.label("ui.help." ~ id ~ ".body", page.t("help." ~ id ~ ".body")));
}

// ----------------------------------------------------------------------------------------------------------------
// URLs
// ----------------------------------------------------------------------------------------------------------------

/// First path segment below /ui ("/ui/projects/PRJ-1" → "projects", "/ui/" → "").
string pageKey(string path) pure {
    enum prefix = "/ui/";
    if (!path.startsWith(prefix)) return "";
    auto rest = path[prefix.length .. $];
    immutable end = rest.indexOf('/');
    return end >= 0 ? rest[0 .. end] : rest;
}

/// A local path below /ui/, else the fallback: blocks open redirects through `next` parameters.
string safeLocalPath(string next, string fallback = "/ui/") pure {
    if (!next.startsWith("/ui/") || next.canFind("//") || next.canFind('\\')) return fallback;
    foreach (char ch; next)
        if (ch < 0x20 || ch == 0x7f) return fallback;
    return next;
}

/// URL with one query parameter set, or removed when the value is empty; other parameters are kept.
string withQueryParam(string uri, string name, string value) {
    import vibe.textfilter.urlencode : urlEncode;

    immutable q = uri.indexOf('?');
    string path = q >= 0 ? uri[0 .. q] : uri;
    string[] parts;
    if (q >= 0)
        foreach (p; uri[q + 1 .. $].split("&"))
            if (p.length && p != name && !p.startsWith(name ~ "=")) parts ~= p;
    if (value.length) parts ~= name ~ "=" ~ urlEncode(value);
    return path ~ (parts.length ? "?" ~ parts.join("&") : "");
}

// ----------------------------------------------------------------------------------------------------------------
// Display helpers
// ----------------------------------------------------------------------------------------------------------------

/// Tabler icon for an SAP icon of the domain.
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://project-definition-triangle-2": return "briefcase";
    case "sap-icon://org-chart": return "sitemap";
    case "sap-icon://activity-2": return "checklist";
    case "sap-icon://flag": return "flag";
    case "sap-icon://money-bills": return "coins";
    case "sap-icon://wallet": return "wallet";
    case "sap-icon://lateness": return "calendar-due";
    case "sap-icon://accept": return "circle-check";
    default: return "file";
    }
}

/// Navigation group (i18n key) of an entity set.
string navGroup(string entitySet) pure {
    return entitySet == "costs" || entitySet == "budgets" ? "ui.group.controlling" : "ui.group.projects";
}

/// Tabler color of a status or a budget situation.
string statusColor(string status) pure {
    switch (status) {
    case "released": return "blue";
    case "approved": return "azure";
    case "confirmed", "reached", "ok", "technically_completed": return "green";
    case "locked", "warning": return "orange";
    case "exceeded": return "red";
    default: return "secondary";
    }
}

/// Tabler color of a Fiori message type.
string severityColor(string severity) pure {
    switch (severity) {
    case "Error": return "red";
    case "Warning": return "orange";
    case "Success": return "green";
    default: return "blue";
    }
}

/// Color of a budget consumption in percent (the limits of the budget situation).
string usageColor(double usage) pure {
    return usage > 100 ? "red" : (usage >= 90 ? "orange" : "green");
}

/// Width of a bar: 0 to 100.
long barWidth(double percent) pure {
    return percent < 0 ? 0 : (percent > 100 ? 100 : cast(long) (percent + 0.5));
}

/// Initials of a name for the avatar.
string initialsOf(string displayName) {
    import std.uni : toUpper;
    import std.utf : byDchar;

    dstring r;
    foreach (part; displayName.split(" "))
        if (part.length && r.length < 2)
            foreach (ch; part.byDchar) {
                r ~= toUpper(ch);
                break;
            }
    return r.length ? r.to!string : "?";
}

/// True for fields that hold an amount of money.
bool isAmount(string field) pure {
    return field.endsWith("Cost") || field.endsWith("Budget") || field.endsWith("Amount");
}

/// Plain text of a JSON value: decimal point, ISO dates.
string jsonText(Json v) @trusted {
    final switch (v.type) {
    case Json.Type.undefined, Json.Type.null_: return "";
    case Json.Type.string: return v.get!string;
    case Json.Type.bool_: return v.get!bool ? "true" : "false";
    case Json.Type.int_, Json.Type.bigInt: return v.to!string;
    case Json.Type.float_: return plainNumber(v.get!double);
    case Json.Type.array, Json.Type.object: return v.toString;
    }
}

/// Number for an input field: decimal point, no grouping, no trailing zeros.
string plainNumber(double d) {
    auto s = format("%.6f", d);
    while (s[$ - 1] == '0') s = s[0 .. $ - 1];
    if (s[$ - 1] == '.') s = s[0 .. $ - 1];
    return s == "-0" ? "0" : s;
}

/// Number for reading: 1234.5 → "1,234.50" (English) or "1.234,50" (German).
string formatNumber(double d, string lang, int minDecimals, int maxDecimals) {
    auto s = format("%.*f", maxDecimals, d);
    immutable negative = s[0] == '-';
    if (negative) s = s[1 .. $];
    immutable dot = s.indexOf('.');
    string whole = dot >= 0 ? s[0 .. dot] : s;
    string decimals = dot >= 0 ? s[dot + 1 .. $] : "";
    while (decimals.length > minDecimals && decimals[$ - 1] == '0') decimals = decimals[0 .. $ - 1];

    immutable german = lang == "de";
    string grouped;
    foreach (i, char ch; whole) {
        if (i && (whole.length - i) % 3 == 0) grouped ~= german ? '.' : ',';
        grouped ~= ch;
    }
    if (decimals.length) grouped ~= (german ? "," : ".") ~ decimals;
    bool zero = true;
    foreach (char ch; grouped) if (ch >= '1' && ch <= '9') zero = false;
    return negative && !zero ? "-" ~ grouped : grouped;
}

/// "2026-12-24" → "12/24/2026" (English) or "24.12.2026" (German); anything else is shown as it is.
string formatDate(string iso, string lang) pure {
    if (iso.length < 10 || iso[4] != '-' || iso[7] != '-') return iso;
    immutable y = iso[0 .. 4], m = iso[5 .. 7], d = iso[8 .. 10];
    return lang == "de" ? d ~ "." ~ m ~ "." ~ y : m ~ "/" ~ d ~ "/" ~ y;
}

/// Date and time (UTC) to the minute.
string formatTime(string iso, string lang) pure {
    return iso.length >= 16 ? formatDate(iso, lang) ~ " " ~ iso[11 .. 16] : formatDate(iso, lang);
}

unittest {
    assert(formatNumber(1234567.5, "en", 2, 2) == "1,234,567.50" && formatNumber(1234567.5, "de", 2, 2) == "1.234.567,50");
    assert(formatNumber(-950, "de", 0, 3) == "-950" && formatNumber(12.345, "en", 0, 3) == "12.345");
    assert(formatNumber(-0.001, "en", 2, 2) == "0.00" && formatNumber(100, "en", 0, 1) == "100");
    assert(plainNumber(1e12) == "1000000000000" && plainNumber(100.5) == "100.5" && plainNumber(-0.0) == "0");
    assert(formatDate("2026-12-24", "de") == "24.12.2026" && formatDate("2026-12-24", "en") == "12/24/2026");
    assert(formatTime("2026-12-08T09:30:00Z", "de") == "08.12.2026 09:30" && formatDate("", "de") == "");
    assert(initialsOf("Project Planner") == "PP" && initialsOf("örsted") == "Ö" && initialsOf("") == "?");
    assert(isAmount("totalPlannedCost") && isAmount("billingAmount") && !isAmount("budgetUsage"));
    assert(barWidth(140) == 100 && barWidth(-3) == 0 && barWidth(49.6) == 50);
    assert(pageKey("/ui/projects/PRJ-1") == "projects" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(withQueryParam("/ui/projects?search=x&lang=en", "lang", "") == "/ui/projects?search=x");
    assert(withQueryParam("/ui/projects", "status", "released") == "/ui/projects?status=released");
    assert(safeLocalPath("/ui/projects/P1?x=1") == "/ui/projects/P1?x=1");
    foreach (evil; ["//evil.example/ui/", "https://evil.example", "/ui//evil.example", "/ui/\\evil", "/ui/a\nb", "/api/v1", ""])
        assert(safeLocalPath(evil) == "/ui/");

    // every entity has its own icon, every page a topic that exists
    static foreach (T; BusinessEntities) assert(tablerIcon(T.icon) != "file", T.icon);
    foreach (key; ["", "projects", "wbs-elements", "network-activities", "milestones", "costs", "budgets", "search",
            "notifications", "profile", "settings", "help"])
        foreach (objectPage; [false, true]) {
            auto wanted = helpTopicsOf(key, objectPage);
            WebPage page;
            assert(wanted.length && helpTopics(page, wanted).length == wanted.length, key);
        }
}
