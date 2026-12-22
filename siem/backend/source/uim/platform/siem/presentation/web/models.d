/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.siem.domain;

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

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by siem.js from the OS preference).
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

    /// Label of a field ("riskScore" → "Risk Score" / "Risikowert").
    string field(string name) {
        return label("field." ~ name, humanize(name));
    }

    /// Label of an enumeration value ("partiallyReceived" → "Partially Received" / "Teilgeliefert").
    string value(string v) {
        return v.length ? label("value." ~ v, humanize(v)) : v;
    }

    /// Label of an entity set ("security-events" → "Security Events" / "Sicherheitsereignisse").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("security-events" → "Security Event").
    string entityOne(string entitySet) {
        return label("entity." ~ entitySet ~ ".one", singularOf(humanize(entitySet)));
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

/// One stored file in a list (file storage page, attachments card of an object page).
struct FileRowView {
    string id;
    string name;
    string icon;           /// tabler icon by file type
    string downloadHref;
    string deleteAction;
    string size;
    string contentType;
    string description;
    string createdBy;
    string createdAt;
    string sha256;
    string attachedLabel;  /// "Incident INC-0001" or ""
    string attachedHref;
    bool canChange;        /// the user may delete it (own file, or Approve)
}

/// File storage page.
struct FilesView {
    FileRowView[] rows;
    string search;
    size_t count;
    string used;           /// "12.5 MB"
    string quota;          /// "1.0 GB" or "" (unlimited)
    long percent;          /// share of the quota
    string maxFile;
    long maxFileBytes;
    bool canUpload;
}

/// Role offered in the user form.
struct RoleChoice {
    string name;
    string label;
    string scopes;         /// localized scope names, comma separated
    bool builtIn;
    bool checked;
    bool disabled;
}

/// One user in the user administration.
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

/// Create / change form of a user.
struct UserFormView {
    string id;
    string action;
    bool isNew;
    bool self;             /// the signed-in user (cannot deactivate or delete themselves)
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

/// Scope column of the authorization matrix.
struct ScopeColumn {
    string name;
    string label;          /// short label
    string description;    /// long label (tooltip)
}

/// One role in the authorization matrix.
struct RoleRowView {
    string href;
    string name;
    string label;
    string description;
    bool builtIn;
    long userCount;
    bool[] grants;         /// aligned with RolesView.scopes
}

/// Role administration: authorization matrix of built-in and custom roles.
struct RolesView {
    ScopeColumn[] scopes;
    RoleRowView[] rows;
}

/// Scope offered in the role form.
struct ScopeChoice {
    string name;
    string label;
    bool checked;
    bool disabled;         /// Display is always granted; TenantAdmin is never grantable
}

/// Create / change / display form of a role.
struct RoleFormView {
    string id;
    string action;
    bool isNew;
    bool builtIn;          /// read only
    string name;
    string label;
    string description;
    ScopeChoice[] scopes;
    string[] holders;      /// usernames holding the role
    string modifiedAt;
    string modifiedBy;
    string[] errors;
    string[string] fieldErrors;
}

/// One entry of the security audit log.
struct AuditRowView {
    string timestamp;
    string actor;
    string action;
    string target;
    bool success;
    string detail;
}

/// Security audit log page.
struct AuditView {
    string search;
    AuditRowView[] rows;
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
    FileRowView[] attachments;  /// files attached to the object
    bool canUpload;
    string maxFile;
    long maxFileBytes;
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

/// Open alert with the highest risk.
struct TopAlertView {
    string href;
    string number;
    string title;
    string severity;
    string severityColor;
    long riskScore;
    string assignedTo;
    string lastSeenAt;
}

/// Count of a dimension (severity, source IP, tactic) with its share of the maximum.
struct CountView {
    string label;
    string href;
    long count;
    long percent;
    string color;
}

/// Overview page of the security operations center.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    TopAlertView[] topAlerts;
    CountView[] severity;
    CountView[] sources;
    CountView[] tactics;
    long openAlerts;
    long alertsLast24h;
    long eventsLast24h;
    long activeIncidents;
    long slaCompliance;
    long mttaMinutes;
    string mttrHours;
    long falsePositiveRate;
    long rulesEnabled;
    long indicatorsActive;
    long assetsMonitored;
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
        "": ["gettingStarted", "notifications"],
        "security-events": ["events"],
        "alerts": ["alerts", "incidents"],
        "incidents": ["incidents", "roles"],
        "correlation-rules": ["rules"],
        "threat-indicators": ["rules"],
        "assets": ["alerts"],
        "search": ["notifications"],
        "notifications": ["notifications"],
        "profile": ["roles"],
        "settings": ["gettingStarted"],
        "files": ["files"],
        "admin": ["administration", "roles"],
    ];
}

/// All help topics: id and tabler icon, in the order of the help page.
static immutable string[2][] helpTopicIndex = [
    ["gettingStarted", "rocket"], ["roles", "shield-lock"], ["events", "activity"], ["alerts", "alert-triangle"],
    ["incidents", "shield"], ["rules", "link"], ["notifications", "bell"], ["files", "files"],
    ["administration", "users-group"], ["api", "api"],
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

/// First path segment below /ui ("/ui/incidents/INC1" → "incidents", "/ui/" → "").
string pageKey(string path) pure {
    enum prefix = "/ui/";
    if (path.length <= prefix.length || path[0 .. prefix.length] != prefix)
        return "";
    auto rest = path[prefix.length .. $];
    foreach (i, ch; rest)
        if (ch == '/') return rest[0 .. i];
    return rest;
}

/// A local path below /ui (no scheme, no "//" host, no backslash), else the fallback: blocks open redirects
/// through `next` parameters.
string safeLocalPath(string next, string fallback) pure {
    import std.string : indexOf;

    enum prefix = "/ui/";
    if (next.length >= prefix.length && next[0 .. prefix.length] == prefix && next.indexOf('\\') < 0
            && next.indexOf("//") < 0)
        return next;
    return fallback;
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

/// "receivedQuantity" → "Received Quantity", "stock-items" → "Stock Items".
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
    // "Id" suffix of reference fields reads better without it: "Asset Id" → "Asset".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://shield": return "shield";
    case "sap-icon://alert": return "alert-triangle";
    case "sap-icon://activity-items": return "activity";
    case "sap-icon://chain-link": return "link";
    case "sap-icon://target-group": return "target";
    case "sap-icon://it-host": return "server";
    case "sap-icon://lateness": return "calendar-due";
    case "sap-icon://employee-rejections": return "user-question";
    case "sap-icon://warning": return "alert-circle";
    case "sap-icon://lab": return "flask";
    case "sap-icon://past": return "history";
    case "sap-icon://locked": return "lock";
    default: return "file";
    }
}

/// Tabler icon of a file by content type and extension.
string fileIcon(string contentType, string name) pure {
    import std.string : lastIndexOf, toLower;

    auto dot = name.lastIndexOf('.');
    auto ext = dot >= 0 ? name[dot + 1 .. $].toLower : "";
    switch (ext) {
    case "pdf": return "file-type-pdf";
    case "zip", "gz", "tgz", "7z", "rar", "tar": return "file-zip";
    case "csv", "xls", "xlsx": return "file-spreadsheet";
    case "doc", "docx", "odt", "rtf": return "file-text";
    case "json", "xml", "yaml", "yml", "log", "txt", "md": return "file-code";
    case "pcap", "pcapng": return "network";
    case "evtx": return "list-details";
    default: break;
    }
    if (contentType.length >= 6 && contentType[0 .. 6] == "image/") return "photo";
    if (contentType.length >= 5 && contentType[0 .. 5] == "text/") return "file-text";
    return "file";
}

/// Navigation group (i18n key suffix "group.<key>") of an entity set.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "incidents", "alerts", "security-events": return "response";
    case "correlation-rules", "threat-indicators": return "detection";
    default: return "inventory";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "active", "enabled", "resolved", "recovered", "closed", "success":
        return "green";
    case "critical", "failure", "red":
        return "red";
    case "open", "high", "amber", "testing", "maintenance":
        return "orange";
    case "acknowledged", "investigating", "medium", "correlated":
        return "yellow";
    case "escalated", "contained", "eradicated", "low", "processed":
        return "blue";
    case "green":
        return "green";
    default:
        return "secondary";
    }
}

/// "Security Events" → "Security Event", "Batches" → "Batch", "Threat Indicators" → "Threat Indicator".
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
    assert(humanize("riskScore") == "Risk Score");
    assert(humanize("threat-indicators") == "Threat Indicators");
    assert(humanize("assetId") == "Asset");
    assert(statusColor("enabled") == "green");
    assert(initialsOf("Security Analyst") == "SA");
    assert(singularOf("Security Events") == "Security Event" && singularOf("Correlation Rules") == "Correlation Rule");
    assert(singularOf("Purchasing Info Records") == "Purchasing Info Record");
    WebPage page;
    assert(page.field("riskScore") == "Risk Score" && page.t("ui.save") == "ui.save");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(formatAmount(12345.5) == "12,345.50" && formatAmount(999) == "999.00" && formatAmount(-1000) == "-1,000.00");
    assert(tablerIcon("sap-icon://shield") == "shield" && tablerIcon("sap-icon://it-host") == "server");
    assert(navGroup("alerts") == "response" && navGroup("correlation-rules") == "detection" && navGroup("assets") == "inventory");
    assert(pageKey("/ui/incidents/INC1") == "incidents" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(withQueryParam("/ui/alerts?search=x&lang=en", "lang", "de") == "/ui/alerts?search=x&lang=de");
    assert(withQueryParam("/ui/alerts?lang=en", "lang", "") == "/ui/alerts");
    assert(contextHelp["incidents"][0] == "incidents" && contextHelp["admin"][0] == "administration");
    assert(fileIcon("application/pdf", "Report.PDF") == "file-type-pdf" && fileIcon("image/png", "x") == "photo");
    assert(pageKey("/ui/admin/users/U1") == "admin" && pageKey("/ui/files") == "files");
    assert(safeLocalPath("/ui/incidents/I1", "/ui/files") == "/ui/incidents/I1");
    assert(safeLocalPath("//evil.example/ui/", "/ui/files") == "/ui/files");
    assert(safeLocalPath("https://evil.example", "/ui/files") == "/ui/files");
    assert(safeLocalPath("/ui//evil.example", "/ui/files") == "/ui/files");
    assert(statusColor("critical") == "red" && statusColor("enabled") == "green");
}
