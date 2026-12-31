/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.gtt.domain;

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

    /// Value of the html data-bs-theme attribute: empty for "auto" (set by gtt.js from the OS preference).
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

    /// Label of a field ("carrierName" → "Carrier" / "Spediteur").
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

    /// Label of an entity set ("shipments" → "Shipments" / "Transporte").
    string entity(string entitySet) {
        return label("entity." ~ entitySet, humanize(entitySet));
    }

    /// Singular label of an entity set ("shipments" → "Shipment").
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
    string attachedLabel;  /// "Shipment · FR-2026-1001" or ""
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

/// Entry of the timeline of a document or process.
struct TimelineEntry {
    string href;
    string icon;
    string color;
    string eventType;
    string title;      /// name or milestone, when it says more than the event type
    string time;
    string location;
    string actor;
    string object;     /// document the event belongs to (timeline of a process)
}

/// Expected event of the tracking model.
struct ExpectedEvent {
    string label;
    string time;
    bool reached;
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
    bool tracked;               /// has a timeline
    string reportHref;          /// form of a new event for the object, or ""
    string reprocessAction;     /// matches an unmatched event again, or ""
    TimelineEntry[] timeline;
    ExpectedEvent[] expected;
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

/// Shipment on its way in the list of the next arrivals.
struct ArrivalView {
    string href;
    string number;
    string name;
    string carrier;
    string destination;
    string plannedArrival;
    string status;
    string statusColor;
    bool overdue;
}

/// Count or rate of a dimension (transport mode, carrier) with the length of its bar.
struct CountView {
    string label;
    string href;
    string value;    /// "3", "92 %"
    string note;     /// "4 shipment(s)" or ""
    long percent;
    string color;
}

/// Overview page of the control tower.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    ArrivalView[] arrivals;
    CountView[] carriers;
    CountView[] modes;
    long activeShipments;
    long inTransit;
    long onTimeRate;
    long arrivedShipments;
    long openDeliveries;
    long openOrders;
    long activeProcesses;
    long averageCompletion;
    long eventsLast24h;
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
        "shipments": ["shipments", "events", "files"],
        "deliveries": ["deliveries", "events", "files"],
        "purchase-orders": ["orders", "deliveries"],
        "sales-orders": ["orders", "deliveries"],
        "tracking-events": ["events"],
        "tracked-processes": ["processes", "models"],
        "locations": ["locations"],
        "tracking-models": ["models", "processes"],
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
    ["gettingStarted", "rocket"], ["shipments", "truck-delivery"], ["deliveries", "package"], ["orders", "shopping-cart"],
    ["events", "activity"], ["processes", "route"], ["models", "sitemap"], ["locations", "map-pin"], ["files", "files"],
    ["notifications", "bell"], ["roles", "shield-lock"], ["administration", "users-group"], ["api", "api"],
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

/// First path segment below /ui ("/ui/shipments/SHP-1" → "shipments", "/ui/" → "").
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

/// "carrierName" → "Carrier Name", "tracking-events" → "Tracking Events".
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
    // "Id" suffix of reference fields reads better without it: "Shipment Id" → "Shipment".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://shipping-status": return "truck-delivery";
    case "sap-icon://supplier": return "package";
    case "sap-icon://cart": return "shopping-cart";
    case "sap-icon://sales-order": return "receipt";
    case "sap-icon://process": return "route";
    case "sap-icon://activity-items": return "activity";
    case "sap-icon://map": return "map-pin";
    case "sap-icon://org-chart": return "sitemap";
    case "sap-icon://alert": return "alert-triangle";
    case "sap-icon://lateness": return "calendar-due";
    case "sap-icon://chain-link": return "link";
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
    case "purchase-orders", "sales-orders": return "orders";
    case "locations", "tracking-models": return "masterData";
    default: return "tracking";
    }
}

/// Tabler icon of an event type.
string eventIcon(string eventType) pure {
    switch (eventType) {
    case "departure": return "plane-departure";
    case "arrival": return "flag";
    case "locationUpdate": return "map-pin";
    case "exception": return "alert-triangle";
    case "sensorReading": return "temperature";
    case "goodsIssue": return "package-export";
    case "goodsReceipt": return "package-import";
    case "proofOfDelivery": return "signature";
    case "milestoneCompletion": return "circle-check";
    default: return "refresh";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "delivered", "completed", "received", "confirmed", "invoiced", "processed", "correlated", "active":
        return "green";
    case "exception", "error":
        return "red";
    case "delayed":
        return "orange";
    case "inTransit", "dispatched", "shipped", "inProgress", "picking", "packing", "accepted":
        return "blue";
    default:
        return "secondary";
    }
}

/// "Shipments" → "Shipment", "Batches" → "Batch", "Deliveries" → "Delivery".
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
    assert(humanize("carrierName") == "Carrier Name");
    assert(humanize("tracking-events") == "Tracking Events");
    assert(humanize("shipmentId") == "Shipment");
    assert(initialsOf("Tracking Specialist") == "TS");
    assert(singularOf("Deliveries") == "Delivery" && singularOf("Shipments") == "Shipment");
    WebPage page;
    assert(page.field("carrierName") == "Carrier Name" && page.t("ui.save") == "ui.save");
    page.tr = (string key, string fallback, const(string)[] args) @safe =>
        key == "field.purchase-orders.orderNumber" ? "Purchase Order" : fallback;
    assert(page.field("orderNumber", "purchase-orders") == "Purchase Order");
    assert(page.field("orderNumber", "sales-orders") == "Order Number");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(displayTime("2026-12-08T09:30:00Z") == "2026-12-08 09:30" && displayTime("") == "");
    assert(tablerIcon("sap-icon://map") == "map-pin" && tablerIcon("sap-icon://unknown") == "file");
    assert(navGroup("shipments") == "tracking" && navGroup("sales-orders") == "orders" && navGroup("locations") == "masterData");
    assert(pageKey("/ui/shipments/SHP-1") == "shipments" && pageKey("/ui/") == "" && pageKey("/ui/help") == "help");
    assert(pageKey("/ui/admin/users/U1") == "admin" && pageKey("/ui/files") == "files");
    assert(withQueryParam("/ui/shipments?search=x&lang=en", "lang", "de") == "/ui/shipments?search=x&lang=de");
    assert(withQueryParam("/ui/shipments?lang=en", "lang", "") == "/ui/shipments");
    assert(fileIcon("application/pdf", "CMR.PDF") == "file-type-pdf" && fileIcon("image/png", "x") == "photo");
    assert(safeLocalPath("/ui/shipments/S1", "/ui/files") == "/ui/shipments/S1");
    assert(safeLocalPath("//evil.example/ui/", "/ui/files") == "/ui/files");
    assert(safeLocalPath("https://evil.example", "/ui/files") == "/ui/files");
    assert(safeLocalPath("/ui//evil.example", "/ui/files") == "/ui/files");
    assert(statusColor("exception") == "red" && statusColor("inTransit") == "blue" && statusColor("draft") == "secondary");
    foreach (topics; contextHelp)
        foreach (id; topics) {
            bool known;
            foreach (t; helpTopicIndex) if (t[0] == id) known = true;
            assert(known, id);
        }
}
