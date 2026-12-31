/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.web.models;

import std.algorithm.searching : canFind;
import std.array : appender, join, split;
import std.ascii : isUpper, toUpper;
import std.conv : to;
import std.format : format;
import vibe.data.json : Json;
import uim.platform.ewm.domain;
import uim.platform.ewm.presentation.web.texts : Texts;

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

/// Data every page shares: shell, user menu, navigation, CSRF token, flash message.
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
    bool home;          /// the overview page is open
    Texts texts;

    /// User interface text in the language of the page.
    string t(string key, string[] args...) {
        return texts.t(key, args);
    }

    bool authenticated() const {
        return userName.length > 0;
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
    bool required;
    bool readonly;
    Option[] options;   /// values of an enum or ref field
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
    string label;       /// sentence that includes the count
    string icon;
    long count;
    string color;
    string href;
}

/// Outbound delivery due for goods issue.
struct DeliveryView {
    string href;
    string number;
    string customer;
    string date;
    string status;
    string statusColor;
    long pickedPercent;
    bool ready;
    string blockers;
}

/// Overview page.
struct DashboardView {
    TileView[] tiles;
    AlertView[] alerts;
    DeliveryView[] deliveries;
    long storageBins;
    long occupiedBins;
    long occupancy;
    long quants;
    string stockQuantity;
    long tasksConfirmedToday;
    string generatedAt;
}

/// Row of the user list.
struct UserRow {
    string id;
    string href;
    string username;
    string displayName;
    string initials;
    string roles;
    string state;
    string stateColor;
    string lastLogin;
    bool locked;
}

/// Entry of the security audit log.
struct AuditRow {
    string time;
    string action;
    string actor;
    string target;
    string detail;
    bool success;
}

/// Role with description and scopes; `selected` in the form of a user.
struct RoleView {
    string name;
    string description;
    string scopes;
    bool selected;
}

/// Form of a user (administration) or of the own profile.
struct UserForm {
    string id;
    string username;
    string displayName;
    string email;
    string language;
    bool active = true;
    bool mustChangePassword;
    bool locked;
    bool isNew;
    bool isSelf;
    RoleView[] roles;
    string[] errors;
    string[string] fieldErrors;

    string error(string field) const {
        return fieldErrors.get(field, "");
    }
}

// ----------------------------------------------------------------------------------------------------------------
// Display helpers
// ----------------------------------------------------------------------------------------------------------------

/// "plannedGoodsIssueDate" → "Planned Goods Issue Date", "storage-bins" → "Storage Bins".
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
    // "Id" suffix of reference fields reads better without it: "Warehouse Id" → "Warehouse".
    if (s.length > 3 && s[$ - 3 .. $] == " Id")
        s = s[0 .. $ - 3];
    return s;
}

/// Tabler icon for an entity (the domain declares SAP icons for the Fiori frontend).
string tablerIcon(string sapIcon) pure {
    switch (sapIcon) {
    case "sap-icon://factory": return "building-warehouse";
    case "sap-icon://grid": return "layout-grid";
    case "sap-icon://product": return "package";
    case "sap-icon://inventory": return "stack-2";
    case "sap-icon://tag": return "box";
    case "sap-icon://inbox": return "truck-loading";
    case "sap-icon://shipping-status": return "truck-delivery";
    case "sap-icon://task": return "list-check";
    case "sap-icon://machine": return "forklift";
    case "sap-icon://checklist-item": return "clipboard-check";
    default: return "file";
    }
}

/// Navigation group (text key) of an entity set, the same grouping as the Fiori launchpad.
string navGroup(string entitySet) pure {
    switch (entitySet) {
    case "warehouses", "storage-bins", "products", "stock-items": return "launchpad.group.structure";
    case "inbound-deliveries", "outbound-deliveries", "handling-units": return "launchpad.group.processes";
    default: return "launchpad.group.execution";
    }
}

/// Tabler color of a status value.
string statusColor(string status) pure {
    switch (status) {
    case "active", "available", "unrestricted", "confirmed", "posted", "goodsIssued",
        "putawayCompleted", "received", "stored", "shipped":
        return "green";
    case "blocked", "blockedPutaway", "blockedRemoval", "cancelled", "offline", "closed", "discontinued":
        return "red";
    case "qualityInspection", "maintenance", "inProcess", "picking", "unloading", "counted", "busy", "urgent":
        return "orange";
    case "planned", "created", "open", "arrived", "inTransit", "high":
        return "blue";
    case "picked", "packed", "loaded":
        return "cyan";
    default:
        return "secondary";
    }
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
    assert(humanize("plannedGoodsIssueDate") == "Planned Goods Issue Date");
    assert(humanize("storage-bins") == "Storage Bins");
    assert(humanize("warehouseId") == "Warehouse");
    assert(statusColor("goodsIssued") == "green");
    assert(initialsOf("Shift Supervisor") == "SS");
    assert(formatNumber(12) == "12" && formatNumber(12.5) == "12.5");
    assert(tablerIcon("sap-icon://factory") == "building-warehouse");
}
