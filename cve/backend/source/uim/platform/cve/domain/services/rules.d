module uim.platform.cve.domain.services.rules;

import std.algorithm.searching : all, any, canFind, startsWith;
import std.ascii : isAlphaNum, isDigit;
import std.datetime.date : Date;
import std.string : indexOf, lastIndexOf, strip, toLower;
import std.utf : count;
import uim.platform.cve.domain.entities;
import uim.platform.cve.domain.enumerations;
import uim.platform.cve.domain.exceptions;
import uim.platform.cve.domain.services.cvss;

@safe:

/// Collects field errors and throws them together.
struct Checks {
    FieldError[] errors;

    void that(bool ok, string field, string key) {
        if (!ok) errors ~= FieldError(field, key);
    }

    void text(string field, string value, size_t max, bool required = false) {
        if (required) that(value.length > 0, field, "errorRequired");
        that(value.count <= max, field, "errorTooLong");
        that(!value.canFind('\0'), field, "errorValue");
    }

    void enforce() {
        if (errors.length) throw new CveException(ErrorKind.validation, "errorValidation", errors);
    }
}

/// CVE-YYYY-NNNN with four or more digits.
bool isCveId(string s) {
    return s.length >= 13 && s.startsWith("CVE-") && s[4 .. 8].all!isDigit && s[8] == '-' && s[9 .. $].all!isDigit;
}

bool isDate(string s) {
    try {
        return Date.fromISOExtString(s).toISOExtString == s;
    } catch (Exception) {
        return false;
    }
}

bool isEmail(string s) {
    immutable at = s.indexOf('@'), dot = s.lastIndexOf('.');
    return at > 0 && dot > at + 1 && dot < cast(long) s.length - 1 && !s.canFind(' ') && !s.canFind('\0') && s.indexOf('@', at + 1) < 0;
}

/// Validates a vulnerability and derives score and severity.
void complete(ref Vulnerability v) {
    Checks c;
    c.that(isCveId(v.cveId), "cveId", "errorCveId");
    c.text("title", v.title, 200, true);
    c.text("description", v.description, 5000);
    c.text("cwe", v.cwe, 20);
    c.text("product", v.product, 200);
    c.text("fixedVersion", v.fixedVersion, 100);
    c.text("reference", v.reference, 500);
    // Links are rendered by the browser: only http(s), never javascript: or data:.
    c.that(!v.reference.length || v.reference.startsWith("https://", "http://") > 0, "reference", "errorUrl");
    c.that(!v.publishedOn.length || isDate(v.publishedOn), "publishedOn", "errorDate");
    v.cvssScore = 0;
    double score;
    if (v.cvssVector.length) {
        if (tryBaseScore(v.cvssVector, score)) v.cvssScore = score;
        else c.that(false, "cvssVector", "errorCvss");
    }
    v.severity = severityOf(v.cvssScore);
    c.enforce();
}

void check(const ref Asset a) {
    Checks c;
    c.text("name", a.name, 200, true);
    c.text("product", a.product, 200);
    c.text("productVersion", a.productVersion, 100);
    c.text("owner", a.owner, 200);
    c.enforce();
}

void check(const ref Finding f) {
    Checks c;
    c.text("vulnerabilityId", f.vulnerabilityId, 64, true);
    c.text("assetId", f.assetId, 64, true);
    c.text("assignee", f.assignee, 200);
    c.text("comment", f.comment, 2000);
    c.that(isDate(f.dueOn), "dueOn", "errorDate");
    // A decision against fixing must be justified.
    if (needsApproval(f.status)) c.that(f.comment.length > 0, "comment", "errorRequired");
    c.enforce();
}

/// Risk acceptance and false positives are decisions reserved for managers.
bool needsApproval(FindingStatus s) pure {
    return s == FindingStatus.accepted || s == FindingStatus.falsePositive;
}

bool isClosed(FindingStatus s) pure {
    return s != FindingStatus.open && s != FindingStatus.inProgress;
}

/// Days to remediate: by severity, shortened for exploited vulnerabilities and highly critical assets.
int remediationDays(Severity severity, bool exploited, Criticality criticality) pure {
    int days;
    final switch (severity) {
    case Severity.critical: days = 7; break;
    case Severity.high: days = 30; break;
    case Severity.medium: days = 90; break;
    case Severity.low: case Severity.none: days = 180; break;
    }
    if (criticality == Criticality.high) days /= 2;
    return exploited && days > 7 ? 7 : days;
}

void checkUser(const ref User u, const string[] languages) {
    Checks c;
    c.that(u.username.length >= 3 && u.username.length <= 64
        && u.username.all!(ch => isAlphaNum(ch) || ch == '.' || ch == '-' || ch == '_'), "username", "errorUsername");
    c.text("displayName", u.displayName, 100, true);
    c.that(!u.email.length || (u.email.length <= 254 && isEmail(u.email)), "email", "errorEmail");
    c.that(!u.language.length || languages.canFind(u.language), "language", "errorValue");
    c.enforce();
}

/// Length first (NIST SP 800-63B): no composition rules, but no trivial or name-based passwords.
void checkPassword(string password, string username, size_t minLength, string field) {
    Checks c;
    immutable n = password.count;
    bool[dchar] distinct;
    foreach (dchar ch; password) distinct[ch] = true;
    c.that(n >= minLength && n <= 128 && distinct.length >= 5
        && !password.toLower.canFind(username.toLower), field, "errorPassword");
    c.enforce();
}

unittest {
    assert(isCveId("CVE-2021-44228") && !isCveId("CVE-21-44228") && !isCveId("CVE-2021-123"));
    assert(isDate("2026-02-28") && !isDate("2026-02-30") && !isDate("20260228"));
    assert(remediationDays(Severity.critical, false, Criticality.high) == 3);
    assert(remediationDays(Severity.high, true, Criticality.low) == 7);

    Vulnerability v;
    v.cveId = "CVE-2021-44228";
    v.title = "t";
    v.reference = "javascript:alert(1)";
    bool rejected;
    try complete(v); catch (CveException e) rejected = e.fields.length == 1 && e.fields[0].field == "reference";
    assert(rejected);

    foreach (bad; ["short", "aaaaaaaaaaaaaaaa", "my-jdoe-password"]) {
        rejected = false;
        try checkPassword(bad, "jdoe", 12, "p"); catch (CveException) rejected = true;
        assert(rejected, bad);
    }
    checkPassword("correct horse battery", "jdoe", 12, "p");
}
