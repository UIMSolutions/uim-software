module uim.platform.cve.application.dtos;

import uim.platform.cve.domain;

@safe:

struct Login {
    string accessToken;
    string refreshToken;       /// empty: the browser keeps its current one
    long expiresAt;            /// of the session
    User user;
}

/// A user together with a password that is shown exactly once.
struct Issued {
    User user;
    string password;
}

/// A finding with the texts of the records it links.
struct FindingView {
    Finding finding;
    Vulnerability vulnerability;
    Asset asset;
    bool overdue;
}

struct Overview {
    long vulnerabilities, assets, exploited;
    long openFindings, overdueFindings, myFindings;
    long[Severity.max + 1] openBySeverity;
    FindingView[] next;            /// the most urgent findings
}

/// A role with the number of users that have it.
struct RoleView {
    RoleDefinition role;
    long users;
}
