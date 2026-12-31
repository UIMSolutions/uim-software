module seed;

import uim.platform.cve;

@safe:

/// Demo data: well-known published vulnerabilities on fictitious assets. Only for an empty store.
void seedDemoData(Services s) {
    auto c = s.cases;
    Principal system;
    system.userId = system.username = "system";
    system.scopes = allRights.dup;
    if (c.queries.vulnerabilities(system, "", "", "").length || c.queries.assets(system, "").length) return;

    string vulnerability(string cveId, string title, string vector, string cwe, string product, string fixed,
        string published, bool exploited) {
        Vulnerability v;
        v.cveId = cveId;
        v.title = title;
        v.cvssVector = vector;
        v.cwe = cwe;
        v.product = product;
        v.fixedVersion = fixed;
        v.publishedOn = published;
        v.exploited = exploited;
        v.reference = "https://nvd.nist.gov/vuln/detail/" ~ cveId;
        v.status = VulnerabilityStatus.confirmed;
        return c.vulnerabilities.create(system, v).id;
    }
    string asset(string name, string product, string version_, string owner, Criticality criticality) {
        Asset a;
        a.name = name;
        a.product = product;
        a.productVersion = version_;
        a.owner = owner;
        a.criticality = criticality;
        return c.assets.create(system, a).id;
    }
    void finding(string vulnerabilityId, string assetId, FindingStatus status, int dueInDays) {
        Finding f;
        f.vulnerabilityId = vulnerabilityId;
        f.assetId = assetId;
        f.status = status;
        f.dueOn = s.clock.date(dueInDays);
        c.findings.create(system, f);
    }

    auto log4j = vulnerability("CVE-2021-44228", "Apache Log4j2 JNDI remote code execution (Log4Shell)",
        "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H", "CWE-502", "Apache Log4j", "2.15.0", "2021-12-10", true);
    auto heartbleed = vulnerability("CVE-2014-0160", "OpenSSL heartbeat information disclosure (Heartbleed)",
        "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N", "CWE-125", "OpenSSL", "1.0.1g", "2014-04-07", true);
    auto pwnkit = vulnerability("CVE-2021-4034", "polkit pkexec local privilege escalation (PwnKit)",
        "CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H", "CWE-787", "polkit", "0.121", "2022-01-28", true);

    auto shop = asset("Web shop", "Apache Log4j", "2.14.1", "E-Commerce", Criticality.high);
    auto gateway = asset("VPN gateway", "OpenSSL", "1.0.1f", "Network", Criticality.high);
    auto build = asset("Build server", "polkit", "0.120", "Engineering", Criticality.medium);

    finding(log4j, shop, FindingStatus.inProgress, -2);
    finding(heartbleed, gateway, FindingStatus.open, 5);
    finding(pwnkit, build, FindingStatus.open, 14);
}
