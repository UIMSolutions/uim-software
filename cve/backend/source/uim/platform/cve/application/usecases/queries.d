module uim.platform.cve.application.usecases.queries;

import std.algorithm.iteration : filter;
import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.array : array;
import std.string : strip, toLower;
import uim.platform.cve.application.dtos;
import uim.platform.cve.application.usecases.access;
import uim.platform.cve.application.usecases.manage_records : Repositories;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

/// Lists and key figures. All need the right Display.
class QueriesUseCase : IQueries {
    private Repositories repos;
    private IClock clock;

    this(Repositories repos, IClock clock) {
        this.repos = repos;
        this.clock = clock;
    }

    /// Highest score first, then newest CVE id.
    Vulnerability[] vulnerabilities(const Principal p, string search, string severity, string status) {
        require(p, Scope.Display);
        auto needle = search.strip.toLower;
        auto result = repos.vulnerabilities.all.filter!(v =>
            (!severity.length || code(v.severity) == severity)
            && (!status.length || code(v.status) == status)
            && matches(needle, v.cveId, v.title, v.product, v.cwe)).array;
        result.sort!((a, b) => a.cvssScore != b.cvssScore ? a.cvssScore > b.cvssScore : a.cveId > b.cveId);
        return result;
    }

    Asset[] assets(const Principal p, string search) {
        require(p, Scope.Display);
        auto needle = search.strip.toLower;
        auto result = repos.assets.all.filter!(a => matches(needle, a.name, a.product, a.owner)).array;
        result.sort!((a, b) => a.name != b.name ? a.name < b.name : a.id < b.id);
        return result;
    }

    /// Earliest due date first. Status "active" selects open and in-progress findings.
    FindingView[] findings(const Principal p, string search, string status, string vulnerabilityId) {
        require(p, Scope.Display);
        auto needle = search.strip.toLower;
        FindingView[] result;
        foreach (f; repos.findings.all) {
            if (vulnerabilityId.length && f.vulnerabilityId != vulnerabilityId) continue;
            if (status == "active" ? isClosed(f.status) : status.length && code(f.status) != status) continue;
            auto v = view(f);
            if (matches(needle, v.vulnerability.cveId, v.vulnerability.title, v.asset.name, f.assignee)) result ~= v;
        }
        result.sort!((a, b) => a.finding.dueOn != b.finding.dueOn
            ? a.finding.dueOn < b.finding.dueOn : a.finding.id < b.finding.id);
        return result;
    }

    FindingView finding(const Principal p, string id) {
        require(p, Scope.Display);
        Finding f;
        if (!repos.findings.tryGet(id, f)) throw notFound();
        return view(f);
    }

    Overview overview(const Principal p) {
        Overview o;
        foreach (v; vulnerabilities(p, "", "", "")) {
            o.vulnerabilities++;
            if (v.exploited && v.status != VulnerabilityStatus.rejected) o.exploited++;
        }
        o.assets = assets(p, "").length;
        foreach (f; findings(p, "", "active", "")) {
            o.openFindings++;
            o.openBySeverity[f.vulnerability.severity]++;
            if (f.overdue) o.overdueFindings++;
            if (f.finding.assignee == p.username) o.myFindings++;
            if (o.next.length < 5) o.next ~= f;
        }
        return o;
    }

    private FindingView view(Finding f) {
        FindingView v;
        v.finding = f;
        repos.vulnerabilities.tryGet(f.vulnerabilityId, v.vulnerability);
        repos.assets.tryGet(f.assetId, v.asset);
        v.overdue = !isClosed(f.status) && f.dueOn < clock.date;
        return v;
    }
}

private bool matches(string needle, string[] values...) {
    if (!needle.length) return true;
    foreach (v; values) if (v.toLower.canFind(needle)) return true;
    return false;
}
