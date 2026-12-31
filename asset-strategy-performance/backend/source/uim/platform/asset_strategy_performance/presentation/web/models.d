/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.asset_strategy_performance.domain;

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

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by asp.js from the OS preference).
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

    /// Label of a field ("equipmentId" → "Equipment" / "Equipment").
    string field(string name) {
        return label("field." ~ name, humanize(name));
    }

    /// Label of a field in an entity set, where it may have a more specific name.
    string field(string name, string entitySet) {
        return label("field." ~ entitySet ~ "." ~ name, field(name));
    }

    /// Label of an enumeration value ("inTransit" → "In Transit" / "Unterwegs").
    string value(string v) {
        return v.length ? label("value." ~ v, humanize(v)) : v;
    }

    /// Label of an entity set ("locations" → "Locations" / "Technische Plätze").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("locations" → "Location").
    string entityOne(string entitySet) {
        return label("entity." ~ entitySet ~ ".one", singularOf(humanize(entitySet)));
    }

    /// Human readable size in the page language: "1.5 MB" (en) / "1,5 MB" (de).
    string bytes(long n) const {
        return localizedBytes(n, lang);
    }
}

/// Size formatted by the domain (`formatBytes`) with the decimal separator of the language.
string localizedBytes(long n, string lang) pure {
    import std.array : replace;
    auto s = formatBytes(n);
    return lang == "de" ? s.replace(".", ",") : s;
}

unittest {
    assert(localizedBytes(1536, "en") == "1.5 KB");
    assert(localizedBytes(1536, "de") == "1,5 KB");
    assert(localizedBytes(512, "de") == "512 B");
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
    string describeAction; /// POST target for a new description
    string previewHref;    /// inline preview (images, plain text) or ""
    string size;
    string contentType;
    string description;
    string createdBy;
    string createdAt;
    string sha256;
    string attachedLabel;  /// "Document · DOC-1001" or ""
    string attachedHref;
    bool canChange;        /// the user may edit the description and delete it (own file, or Approve)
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
    string copiedFrom;     /// label of the role a new role was copied from, or ""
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
    bool canCreate;
    FilterView[] filters;
}

/// Field filter of a deep link ("Overdue: Yes"), removable in the list.
struct FilterView {
    string name;
    string value;
    string label;
    string removeHref;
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
    string hint;
}

/// Row of an insight table (risk profile, equipment below a location).
struct InsightRow {
    string href;       /// "" if the object no longer exists
    string title;
    string subtitle;
    string[] cells;    /// [level, quantity / revision]
    long indent;       /// nesting level (location hierarchy)
    string status;
    string statusColor;
}

/// Read-only table on the object page computed by the asset strategy operations.
struct InsightView {
    string key;
    string title;
    string icon;
    string empty;
    string[] columns;
    InsightRow[] rows;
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
    string storedStatus;        /// enum value before the change
    string statusColor;
    FieldView[] fields;
    FieldView[] systemFields;
    string[] errors;
    bool canDelete;
    bool locked;                /// released: only the status may change
    InsightView[] insights;     /// risk profile / installed equipment
    Option[] createLinks;       /// follow-up objects (value: href, label)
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

/// Decision pending with the asset manager (oldest first).
struct ApprovalView {
    string href;
    string number;
    string name;
    string entity;
    string since;
    long waitingDays;
    string priority;
    bool critical;
    string status;
    string statusColor;
}

/// Count of a dimension (criticality, equipment) with the length of its bar.
struct CountView {
    string label;
    string href;
    string value;    /// "3"
    string note;     /// status or ""
    long percent;
    string color;
}

/// Cell of the 5 × 5 risk matrix (likelihood × consequence).
struct MatrixCell {
    long likelihood;
    long consequence;
    long count;
    string color;    /// tabler color of the risk level
    string href;     /// equipment of the cell
    string label;    /// accessible description
}

/// Overview page of the asset performance cockpit.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    ApprovalView[] approvals;
    CountView[] hotspots;
    CountView[] criticality;
    MatrixCell[][] matrix;      /// rows: likelihood 5 → 1, columns: consequence 1 → 5
    long unassessed;
    long equipment;
    long criticalEquipment;
    long availability;
    long inMaintenance;
    long maintenanceOverdue;
    long openFailureModes;
    long highRiskFailureModes;
    long averageRpn;
    long indicatorsCritical;
    long indicatorsWarning;
    long assessedShare;
    long releasedInstructions;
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
        "": ["gettingStarted", "criticality", "notifications"],
        "locations": ["assetRegister"],
        "models": ["assetRegister"],
        "equipment": ["assetRegister", "criticality"],
        "functions": ["fmea"],
        "failure-modes": ["fmea"],
        "assessments": ["criticality"],
        "instructions": ["instructions", "files"],
        "indicators": ["condition"],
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
    ["gettingStarted", "rocket"], ["assetRegister", "building-factory-2"], ["criticality", "grid-dots"],
    ["fmea", "bug"], ["instructions", "tool"], ["condition", "chart-line"], ["files", "files"],
    ["notifications", "bell"], ["roles", "shield-lock"], ["administration", "settings"], ["api", "api"],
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

/// First path segment below /ui ("/ui/equipment/EQ-1001" → "equipment", "/ui/" → "").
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

/// "equipmentNumber" → "Equipment Number", "failure-modes" → "Failure Modes".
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
    // "Id" suffix of reference fields reads better without it: "Location Id" → "Location".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://factory": return "building-factory-2";
    case "sap-icon://product": return "box";
    case "sap-icon://machine": return "engine";
    case "sap-icon://process": return "sitemap";
    case "sap-icon://quality-issue": return "bug";
    case "sap-icon://inspection": return "clipboard-check";
    case "sap-icon://wrench": return "tool";
    case "sap-icon://line-chart": return "chart-line";
    case "sap-icon://alert": return "alert-triangle";
    case "sap-icon://lateness": return "calendar-due";
    case "sap-icon://locked": return "lock";
    case "sap-icon://pending": return "hourglass";
    case "sap-icon://accept": return "circle-check";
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
    case "eml", "msg": return "mail";
    default: break;
    }
    if (contentType.length >= 6 && contentType[0 .. 6] == "image/") return "photo";
    if (contentType.length >= 5 && contentType[0 .. 5] == "text/") return "file-text";
    return "file";
}

/// Navigation group (i18n key suffix "group.<key>") of an entity set.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "locations", "models", "equipment": return "assetRegister";
    case "indicators": return "condition";
    default: return "strategy";
    }
}

/// Tabler color of a status value (also of criticality, risk and condition values).
string statusColor(string status) pure {
    switch (status) {
    case "active", "published", "released", "approved", "mitigated", "operational", "normal", "low":
        return "green";
    case "rejected", "failed", "critical", "high":
        return "red";
    case "inMaintenance", "degraded", "warning", "medium", "accepted":
        return "orange";
    case "inReview", "inProgress", "analyzed", "mitigationPlanned", "completed", "underConstruction":
        return "blue";
    case "standby", "identified", "planned":
        return "cyan";
    case "obsolete", "decommissioned", "archived", "closed":
        return "dark";
    default:
        return "secondary";
    }
}

/// "Products" → "Product", "Batches" → "Batch", "Deliveries" → "Delivery".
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

/// "2026-12-08T09:30:00Z" → "2026-12-08 09:30"; "" → "".
string displayTime(string iso) pure {
    return iso.length >= 16 ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
}

unittest {
    assert(humanize("equipmentNumber") == "Equipment Number");
    assert(humanize("failure-modes") == "Failure Modes");
    assert(humanize("locationId") == "Location");
    assert(initialsOf("Reliability Engineer") == "RE");
    assert(singularOf("Deliveries") == "Delivery" && singularOf("Locations") == "Location");
    WebPage page;
    assert(page.field("equipmentNumber") == "Equipment Number" && page.t("ui.save") == "ui.save");
    page.tr = (string key, string fallback, const(string)[] args) @safe =>
        key == "field.failure-modes.name" ? "Title" : fallback;
    assert(page.field("name", "failure-modes") == "Title");
    assert(page.field("name", "equipment") == "Name");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(displayTime("2026-12-08T09:30:00Z") == "2026-12-08 09:30" && displayTime("") == "");
    assert(tablerIcon("sap-icon://machine") == "engine" && tablerIcon("sap-icon://unknown") == "file");
    assert(navGroup("equipment") == "assetRegister" && navGroup("indicators") == "condition" && navGroup("failure-modes") == "strategy");
    assert(pageKey("/ui/equipment/EQ-1001") == "equipment" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(pageKey("/ui/admin/users/U1") == "admin" && pageKey("/ui/files") == "files");
    assert(withQueryParam("/ui/equipment?search=x&lang=en", "lang", "de") == "/ui/equipment?search=x&lang=de");
    assert(withQueryParam("/ui/equipment?lang=en", "lang", "") == "/ui/equipment");
    assert(fileIcon("application/pdf", "DRAWING.PDF") == "file-type-pdf" && fileIcon("image/png", "x") == "photo");
    assert(safeLocalPath("/ui/equipment/EQ-1", "/ui/files") == "/ui/equipment/EQ-1");
    assert(safeLocalPath("//evil.example/ui/", "/ui/files") == "/ui/files");
    assert(safeLocalPath("https://evil.example", "/ui/files") == "/ui/files");
    assert(safeLocalPath("/ui//evil.example", "/ui/files") == "/ui/files");
    assert(statusColor("critical") == "red" && statusColor("inReview") == "blue" && statusColor("draft") == "secondary");
    foreach (topics; contextHelp)
        foreach (id; topics) {
            bool known;
            foreach (t; helpTopicIndex) if (t[0] == id) known = true;
            assert(known, id);
        }
}
