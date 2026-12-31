/// What the Diet templates show. Texts are localized already; the templates only escape and arrange them.
module uim.platform.cve.presentation.web.models;

import std.array : replace;
import std.conv : to;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.configuration : languageNames, languageTag, MessageCatalogs;

@safe:

struct NavItem { string href, icon, label; bool active; }

/// Texts and frame of a page.
struct Page {
    MessageCatalogs messages;
    string language = "en";
    string title;
    string notice;             /// text of a success message
    string userName, userRole;
    NavItem[] nav;
    string details = "/details";  /// what the right sidebar shows first

    string t(string key, const string[] arguments...) const {
        auto text = messages.text(language, key);
        foreach (i, a; arguments) text = text.replace("{" ~ i.to!string ~ "}", a);
        return text;
    }

    string tag() const { return languageTag(language); }
    immutable(string[2][]) languages() const { return languageNames; }

    /// "Read", "Maintain: Assets", …
    string right(Scope s) const {
        final switch (s) {
        case Scope.Display: return t("rightRead");
        case Scope.Approve: return t("rightApprove");
        case Scope.Vulnerabilities: return maintain("navVulnerabilities");
        case Scope.Assets: return maintain("navAssets");
        case Scope.Findings: return maintain("navFindings");
        case Scope.Users: return maintain("navUsers");
        case Scope.Roles: return maintain("navRoles");
        case Scope.Audit: return t("rightRead") ~ ": " ~ t("navAudit");
        }
    }

    private string maintain(string key) const { return t("rightMaintain") ~ ": " ~ t(key); }

    /// Built-in roles are translated, own ones have the name that was given to them.
    string role(string name) const {
        foreach (r; builtInRoles) if (r.name == name) return t("role_" ~ name);
        return name;
    }

    /// Text of an enumeration value, e.g. severity_high.
    string codeText(E)(const E value) const { return t(kindOf!E ~ "_" ~ code(value)); }
}

private template kindOf(E) {
    static if (is(E == Severity)) enum kindOf = "severity";
    else static if (is(E == VulnerabilityStatus)) enum kindOf = "vulnerabilityStatus";
    else static if (is(E == FindingStatus)) enum kindOf = "findingStatus";
    else enum kindOf = "criticality";
}

struct Cell {
    string text;
    string color;              /// not empty: shown as a badge
    string sub;                /// second line
}

struct Option { string value, text; bool selected, disabled; }

struct Row {
    string href, details, name;
    Cell[] cells;
}

struct Filter { string name, label; Option[] options; }

struct ListView {
    string path;
    string[] headers;
    Row[] rows;
    Filter[] filters;
    bool searchable = true;
    string search;
    string createHref;
    string previousHref, nextHref;
    size_t from, to, total;
}

struct Field {
    string name, label;
    string type = "text";      /// text, email, url, password, date, area, select, check, rights
    bool required;
    string hint;
    Option[] options;
    string value, error;
    bool readOnly;
}

struct Action { string href, icon, label, confirm; }

struct FormView {
    string path;               /// where the form is sent to
    bool isNew;
    string back;
    Field[] fields;
    long version_;
    bool editable = true;
    string error, hint;
    string submit;             /// label of the button
    Action reset, remove;      /// shown when they have a label
}

struct Line { string label; Cell value; string href; }

struct DetailsView {
    string title, sub;
    Line[] lines;
    string listTitle;
    Row[] list;
    Action[] actions;
}

string colorOf(E)(const E value) {
    static if (is(E == Severity)) {
        final switch (value) {
        case Severity.critical: return "red";
        case Severity.high: return "orange";
        case Severity.medium: return "yellow";
        case Severity.low: return "azure";
        case Severity.none: return "secondary";
        }
    } else static if (is(E == VulnerabilityStatus)) {
        final switch (value) {
        case VulnerabilityStatus.new_: return "azure";
        case VulnerabilityStatus.analyzing: return "blue";
        case VulnerabilityStatus.confirmed: return "orange";
        case VulnerabilityStatus.rejected: return "secondary";
        }
    } else static if (is(E == FindingStatus)) {
        final switch (value) {
        case FindingStatus.open: return "orange";
        case FindingStatus.inProgress: return "blue";
        case FindingStatus.fixed: return "green";
        case FindingStatus.accepted: return "purple";
        case FindingStatus.falsePositive: return "secondary";
        }
    } else {
        final switch (value) {
        case Criticality.high: return "red";
        case Criticality.medium: return "yellow";
        case Criticality.low: return "azure";
        }
    }
}

/// "2026-12-31T10:00:00Z" → "2026-12-31 10:00 UTC"
string timeText(string iso) {
    return iso.length < 16 ? iso : iso[0 .. 10] ~ " " ~ iso[11 .. 16] ~ " UTC";
}
