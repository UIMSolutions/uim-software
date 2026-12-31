module uim.platform.cve.domain.services.cvss;

import std.array : split;
import std.math : pow, floor;
import std.string : startsWith;
import uim.platform.cve.domain.enumerations : Severity;

@safe:

/// CVSS v3.0 / v3.1 base score (FIRST specification, section 7.1).
/// False when the vector is malformed, incomplete or names a metric twice.
bool tryBaseScore(string vector, out double score) {
    if (!vector.startsWith("CVSS:3.1/") && !vector.startsWith("CVSS:3.0/")) return false;
    string[string] m;
    foreach (part; vector.split("/")[1 .. $]) {
        auto kv = part.split(":");
        if (kv.length != 2 || kv[0] in m) return false;
        m[kv[0]] = kv[1];
    }
    immutable changed = m.get("S", "") == "C";
    if (!changed && m.get("S", "") != "U") return false;

    bool ok = true;
    double weight(string metric, const double[string] values) {
        if (auto v = m.get(metric, "") in values) return *v;
        ok = false;
        return 0;
    }
    immutable av = weight("AV", ["N": 0.85, "A": 0.62, "L": 0.55, "P": 0.2]);
    immutable ac = weight("AC", ["L": 0.77, "H": 0.44]);
    immutable pr = weight("PR", changed ? ["N": 0.85, "L": 0.68, "H": 0.5] : ["N": 0.85, "L": 0.62, "H": 0.27]);
    immutable ui = weight("UI", ["N": 0.85, "R": 0.62]);
    const cia = ["H": 0.56, "L": 0.22, "N": 0.0];
    immutable c = weight("C", cia), i = weight("I", cia), a = weight("A", cia);
    if (!ok) return false;

    immutable iss = 1 - (1 - c) * (1 - i) * (1 - a);
    immutable impact = changed ? 7.52 * (iss - 0.029) - 3.25 * pow(iss - 0.02, 15.0) : 6.42 * iss;
    immutable exploitability = 8.22 * av * ac * pr * ui;
    if (impact <= 0) score = 0;
    else {
        immutable raw = changed ? 1.08 * (impact + exploitability) : impact + exploitability;
        score = roundUp(raw < 10 ? raw : 10);
    }
    return true;
}

/// "Roundup" of the specification: smallest number with one decimal that is not below the input.
private double roundUp(double x) pure {
    immutable n = cast(long) floor(x * 100_000 + 0.5);
    return n % 10_000 == 0 ? n / 100_000.0 : (n / 10_000 + 1) / 10.0;
}

Severity severityOf(double score) pure {
    if (score <= 0) return Severity.none;
    if (score < 4) return Severity.low;
    if (score < 7) return Severity.medium;
    if (score < 9) return Severity.high;
    return Severity.critical;
}

unittest {
    double s;
    // Published scores: Log4Shell, Heartbleed, reflected XSS, no impact
    assert(tryBaseScore("CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H", s) && s == 10.0);
    assert(tryBaseScore("CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N", s) && s == 7.5);
    assert(tryBaseScore("CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N", s) && s == 6.1);
    assert(tryBaseScore("CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H", s) && s == 9.8);
    assert(tryBaseScore("CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:N", s) && s == 0);
    assert(!tryBaseScore("CVSS:3.1/AV:N/AC:L", s));
    assert(!tryBaseScore("CVSS:3.1/AV:N/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H", s));
    assert(!tryBaseScore("AV:N/AC:L/Au:N/C:P/I:P/A:P", s));
    assert(severityOf(8.9) == Severity.high && severityOf(9.0) == Severity.critical);
}
