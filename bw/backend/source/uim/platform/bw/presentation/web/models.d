/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.bw.domain;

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
    string groupKey;    /// stable key of the group ("modeling"), remembers the collapsed state of the group
}

/// Group of the sidebar navigation: a header that collapses its items.
struct NavGroup {
    string key;
    string label;
    NavItem[] items;
    bool active;        /// contains the current page (always shown expanded)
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

    /// The navigation in its groups, in order of appearance.
    NavGroup[] navGroups() const {
        NavGroup[] result;
        foreach (item; nav) {
            if (!result.length || result[$ - 1].key != item.groupKey)
                result ~= NavGroup(item.groupKey, item.group);
            result[$ - 1].items ~= item;
            result[$ - 1].active |= item.active;
        }
        return result;
    }

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by bw.js from the OS preference).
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

    /// Date and time of an ISO timestamp in the page language ("2026-12-08 09:30" / "08.12.2026 09:30").
    string time(string iso) const {
        return localTime(iso, lang);
    }

    /// Byte count in the page language ("1.5 MB" / "1,5 MB").
    string bytes(long n) const {
        return localNumber(formatBytes(n), lang);
    }

    /// Number without trailing zeros in the page language ("1234.5" / "1234,5").
    string number(double d) const {
        return localNumber(formatNumber(d), lang);
    }

    /// Label of an entity set ("data-sources" → "Data Sources" / "Datenquellen").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("data-sources" → "Data Source").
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
    string describeAction; /// POST target that changes the description
    string size;
    string contentType;
    string description;
    string createdBy;
    string createdAt;
    string sha256;
    string attachedLabel;  /// "Data Source · 2LIS_11_VAITM" or ""
    string attachedHref;
    bool canChange;        /// the user may change or delete it (own file, or Approve)
}

/// File storage page.
struct FilesView {
    FileRowView[] rows;
    string search;
    string sort = "newest";   /// newest, oldest, name, size
    string kind;              /// file type filter: "" (all), document, sheet, image, archive, text, other
    string[] kinds;           /// file types present in the tenant (filter options)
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
    string scopeNames;     /// scope names, space separated (data attribute for the effective-rights preview)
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
    ScopeColumn[] allScopes;   /// columns of the effective-rights preview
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

/// Attention counter of the dashboard (also the notifications of the top bar).
struct AlertView {
    string label;
    string icon;
    long count;
    string color;
    string href;
}

/// Latest process chain run.
struct RunView {
    string href;
    string number;
    string name;
    string status;
    string statusColor;
    long records;
    string duration;
    string startedAt;
    string message;
}

/// Next scheduled process chain run.
struct NextRunView {
    string href;
    string name;
    string description;
    string schedule;
    string nextRunAt;
    string lastStatus;
    string lastStatusColor;
}

/// Count of a dimension (object version, source system, query) with its share of the maximum.
struct CountView {
    string label;
    string href;
    long count;
    long percent;
    string color;
}

/// Overview page of the warehouse.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    RunView[] recentRuns;
    NextRunView[] nextRuns;
    CountView[] versions;
    CountView[] sourceSystems;
    CountView[] topQueries;
    long objects;
    long activeShare;
    long chainRuns;
    long successRate;
    long records;
    string avgChainSeconds;
    long queries;
    long failedRuns;
    long chainsScheduled;
    long sourceSystemCount;
    long apisPublished;
    string queryEngine;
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
        "info-areas": ["modeling"],
        "info-objects": ["modeling", "versions"],
        "hierarchies": ["modeling"],
        "adsos": ["modeling"],
        "composite-providers": ["modeling", "versions"],
        "open-hub-destinations": ["modeling"],
        "data-sources": ["integration"],
        "transformations": ["integration"],
        "data-transfer-processes": ["integration", "monitor"],
        "process-chains": ["integration", "monitor"],
        "data-flows": ["integration"],
        "run-logs": ["monitor"],
        "queries": ["analytics"],
        "planning-objects": ["planning"],
        "api-definitions": ["analytics"],
        "analysis-authorizations": ["roles", "administration"],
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
    ["gettingStarted", "rocket"], ["roles", "shield-lock"], ["versions", "git-branch"], ["modeling", "cube"],
    ["integration", "arrows-right-left"], ["monitor", "activity"], ["analytics", "chart-bar"], ["planning", "calculator"],
    ["notifications", "bell"], ["files", "files"], ["administration", "users-group"], ["api", "api"],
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

/// First path segment below /ui ("/ui/queries/QRY1" → "queries", "/ui/" → "").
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
    // "Id" suffix of reference fields reads better without it: "Provider Id" → "Provider".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://folder-blank": return "folder";
    case "sap-icon://dimension": return "box";
    case "sap-icon://tree": return "binary-tree";
    case "sap-icon://table-view": return "table";
    case "sap-icon://combine": return "stack-2";
    case "sap-icon://outbox": return "send";
    case "sap-icon://database": return "database";
    case "sap-icon://process": return "transform";
    case "sap-icon://journey-arrive": return "truck-delivery";
    case "sap-icon://chain-link": return "link";
    case "sap-icon://org-chart": return "hierarchy-2";
    case "sap-icon://activity-items": return "activity";
    case "sap-icon://filter-analytics": return "chart-bar";
    case "sap-icon://simulate": return "calculator";
    case "sap-icon://connected": return "api";
    case "sap-icon://locked": return "lock";
    case "sap-icon://error": return "circle-x";
    case "sap-icon://alert": return "alert-triangle";
    case "sap-icon://past": return "history";
    case "sap-icon://pending": return "clock-pause";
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
    case "parquet", "avro", "orc": return "database";
    default: break;
    }
    if (contentType.length >= 6 && contentType[0 .. 6] == "image/") return "photo";
    if (contentType.length >= 5 && contentType[0 .. 5] == "text/") return "file-text";
    return "file";
}

/// File type for the filter of the file storage (i18n key suffix "files.kind.<kind>"), derived like the icon.
string fileKind(string contentType, string name) pure {
    switch (fileIcon(contentType, name)) {
    case "file-type-pdf", "file-text": return "document";
    case "file-spreadsheet": return "sheet";
    case "photo": return "image";
    case "file-zip": return "archive";
    case "file-code", "database": return "data";
    default: return "other";
    }
}

/// File types in the order of the filter.
immutable string[] fileKinds = ["document", "sheet", "data", "image", "archive", "other"];

/// Navigation group (i18n key suffix "group.<key>") of an entity set.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "info-areas", "info-objects", "hierarchies", "adsos", "composite-providers", "open-hub-destinations":
        return "modeling";
    case "data-sources", "transformations", "data-transfer-processes", "process-chains", "data-flows", "run-logs":
        return "integration";
    case "queries", "planning-objects", "api-definitions":
        return "consumption";
    default:
        return "governance";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "active", "succeeded", "success", "green":
        return "green";
    case "failed", "failure", "red":
        return "red";
    case "revised", "warning":
        return "orange";
    case "draft", "running":
        return "blue";
    case "obsolete", "never":
        return "secondary";
    default:
        return "secondary";
    }
}

/// "Data Sources" → "Data Source", "Batches" → "Batch", "Hierarchies" → "Hierarchy".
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

/// Date and time of an ISO timestamp: en "2026-12-08 09:30", de "08.12.2026 09:30"; "" → "—".
string localTime(string iso, string lang) pure {
    if (!iso.length) return "—";
    if (iso.length < 16) return iso;
    return lang == "de"
        ? iso[8 .. 10] ~ "." ~ iso[5 .. 7] ~ "." ~ iso[0 .. 4] ~ " " ~ iso[11 .. 16]
        : iso[0 .. 10] ~ " " ~ iso[11 .. 16];
}

/// Formatted English number in the conventions of a language: German swaps the decimal and group separators.
string localNumber(string formatted, string lang) pure {
    if (lang != "de") return formatted;
    auto r = formatted.dup;
    foreach (ref ch; r)
        ch = ch == '.' ? ',' : (ch == ',' ? '.' : ch);
    return r.idup;
}

unittest {
    assert(localTime("2026-12-08T09:30:00Z", "en") == "2026-12-08 09:30");
    assert(localTime("2026-12-08T09:30:00Z", "de") == "08.12.2026 09:30");
    assert(localTime("", "de") == "—" && localTime("2026", "de") == "2026");
    assert(localNumber("12,345.50", "de") == "12.345,50" && localNumber("1.5 MB", "en") == "1.5 MB");
    WebPage de;
    de.lang = "de";
    assert(de.bytes(1536) == "1,5 KB" && de.number(0.25) == "0,25" && de.time("2026-01-02T03:04:05Z") == "02.01.2026 03:04");
}

unittest {
    assert(humanize("recordCount") == "Record Count");
    assert(humanize("data-sources") == "Data Sources");
    assert(humanize("providerId") == "Provider");
    assert(statusColor("active") == "green" && statusColor("revised") == "orange");
    assert(initialsOf("Data Engineer") == "DE");
    assert(singularOf("Data Sources") == "Data Source" && singularOf("Hierarchies") == "Hierarchy");
    assert(singularOf("Purchasing Info Records") == "Purchasing Info Record");
    WebPage page;
    assert(page.field("recordCount") == "Record Count" && page.t("ui.save") == "ui.save");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(formatAmount(12345.5) == "12,345.50" && formatAmount(999) == "999.00" && formatAmount(-1000) == "-1,000.00");
    assert(tablerIcon("sap-icon://database") == "database" && tablerIcon("sap-icon://table-view") == "table");
    assert(navGroup("adsos") == "modeling" && navGroup("process-chains") == "integration" && navGroup("queries") == "consumption");
    assert(navGroup("analysis-authorizations") == "governance");
    assert(pageKey("/ui/queries/QRY1") == "queries" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(withQueryParam("/ui/queries?search=x&lang=en", "lang", "de") == "/ui/queries?search=x&lang=de");
    assert(withQueryParam("/ui/queries?lang=en", "lang", "") == "/ui/queries");
    assert(contextHelp["process-chains"][0] == "integration" && contextHelp["admin"][0] == "administration");
    assert(fileIcon("application/pdf", "Report.PDF") == "file-type-pdf" && fileIcon("image/png", "x") == "photo");
    assert(fileKind("application/pdf", "a.pdf") == "document" && fileKind("text/csv", "p.csv") == "sheet");
    assert(fileKind("image/png", "x") == "image" && fileKind("", "a.bin") == "other" && fileKind("", "x.json") == "data");
    assert(pageKey("/ui/admin/users/U1") == "admin" && pageKey("/ui/files") == "files");
    assert(safeLocalPath("/ui/queries/Q1", "/ui/files") == "/ui/queries/Q1");
    assert(safeLocalPath("//evil.example/ui/", "/ui/files") == "/ui/files");
    assert(safeLocalPath("https://evil.example", "/ui/files") == "/ui/files");
    assert(safeLocalPath("/ui//evil.example", "/ui/files") == "/ui/files");
    assert(statusColor("failed") == "red" && statusColor("succeeded") == "green");
    WebPage nav;
    nav.nav = [NavItem("/a", "A", "x", "Modeling", false, "modeling"), NavItem("/b", "B", "x", "Modeling", true, "modeling"),
        NavItem("/c", "C", "x", "Workspace", false, "workspace")];
    auto groups = nav.navGroups;
    assert(groups.length == 2 && groups[0].items.length == 2 && groups[0].active && !groups[1].active);
}
