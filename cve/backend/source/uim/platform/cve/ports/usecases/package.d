module uim.platform.cve.ports.usecases;

import uim.platform.cve.application.dtos;
import uim.platform.cve.domain;

@safe:

/// Driving ports: everything the presentation layer can ask for. Every method checks the rights of the caller.
/// `change` edits the stored record; `expected` is the version the client has read.

interface IAuthentication {
    Login login(string username, string password);
    Login refresh(string refreshToken);
    /// Principal of an access token, with the current rights.
    Principal authenticate(string accessToken);
    /// Principal of a session, for pages that are rendered by the server. The token is not exchanged.
    Principal resume(string refreshToken);
    void logout(string refreshToken);
    Login changePassword(const Principal p, string current, string replacement);
    User profile(const Principal p);
    User updateProfile(const Principal p, scope void delegate(ref User) @safe change);
}

/// T: Vulnerability, Asset or Finding.
interface IManageRecords(T) {
    T get(const Principal p, string id);
    T create(const Principal p, T record);
    T update(const Principal p, string id, long expected, scope void delegate(ref T) @safe change);
    void remove(const Principal p, string id);
}

interface IQueries {
    Vulnerability[] vulnerabilities(const Principal p, string search, string severity, string status);
    Asset[] assets(const Principal p, string search);
    /// Status "active" selects open and in-progress findings.
    FindingView[] findings(const Principal p, string search, string status, string vulnerabilityId);
    FindingView finding(const Principal p, string id);
    Overview overview(const Principal p);
}

interface IManageUsers {
    User[] list(const Principal p, string search);
    User get(const Principal p, string id);
    Issued create(const Principal p, User user);
    User update(const Principal p, string id, long expected, scope void delegate(ref User) @safe change);
    Issued resetPassword(const Principal p, string id);
    void remove(const Principal p, string id);
}

interface IManageRoles {
    /// Built-in roles first. Also for user managers, who assign them.
    RoleView[] list(const Principal p);
    RoleView get(const Principal p, string id);
    RoleDefinition create(const Principal p, RoleDefinition role);
    RoleDefinition update(const Principal p, string id, long expected,
        scope void delegate(ref RoleDefinition) @safe change);
    void remove(const Principal p, string id);
}

interface IReadAudit {
    /// Newest first.
    AuditEntry[] recent(const Principal p);
}

/// All driving ports, handed to the presentation layer by the composition root.
struct UseCases {
    IAuthentication authentication;
    IManageRecords!Vulnerability vulnerabilities;
    IManageRecords!Asset assets;
    IManageRecords!Finding findings;
    IQueries queries;
    IManageUsers users;
    IManageRoles roles;
    IReadAudit audit;

    IManageRecords!T records(T)() {
        static if (is(T == Vulnerability)) return vulnerabilities;
        else static if (is(T == Asset)) return assets;
        else return findings;
    }
}
