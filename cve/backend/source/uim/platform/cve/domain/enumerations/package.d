module uim.platform.cve.domain.enumerations;

@safe:

/// Severity bands of CVSS v3.1.
enum Severity { none, low, medium, high, critical }

/// Life cycle of a vulnerability record.
enum VulnerabilityStatus { new_, analyzing, confirmed, rejected }

/// Life cycle of a finding (a vulnerability on an asset).
enum FindingStatus { open, inProgress, fixed, accepted, falsePositive }

enum Criticality { low, medium, high }

/// Rights checked by the use cases. A role is a set of rights.
enum Scope {
    Display,           /// read vulnerabilities, assets and findings
    Vulnerabilities,   /// maintain vulnerabilities
    Assets,            /// maintain assets
    Findings,          /// maintain findings
    Approve,           /// accept risks and mark false positives
    Users,             /// manage users
    Roles,             /// manage roles
    Audit              /// read the audit log
}

/// Text form of an enum used by the API and the store ("new_" → "new").
string code(E)(E value) if (is(E == enum)) {
    import std.conv : to;
    import std.string : chomp;
    return value.to!string.chomp("_");
}

/// Reads the text form; false when it is unknown.
bool tryParse(E)(string text, out E value) if (is(E == enum)) {
    import std.traits : EnumMembers;
    static foreach (m; EnumMembers!E)
        if (code(m) == text) {
            value = m;
            return true;
        }
    return false;
}

unittest {
    VulnerabilityStatus s;
    assert(tryParse("new", s) && s == VulnerabilityStatus.new_);
    assert(!tryParse("New", s));
    assert(code(FindingStatus.inProgress) == "inProgress");
}
