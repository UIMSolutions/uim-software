module uim.platform.cve.application.usecases.manage_records;

import std.algorithm.searching : any;
import std.string : toUpper;
import uim.platform.cve.application.usecases.access;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

struct Repositories {
    IRepository!Vulnerability vulnerabilities;
    IRepository!Asset assets;
    IRepository!Finding findings;
}

/// Create, read, update and delete for vulnerabilities, assets and findings. Reading needs Display, changing
/// needs the right for the kind of record, and decisions against fixing a finding need Approve.
class RecordsUseCase(T) : IManageRecords!T {
    static if (is(T == Vulnerability)) private enum maintain = Scope.Vulnerabilities;
    else static if (is(T == Asset)) private enum maintain = Scope.Assets;
    else private enum maintain = Scope.Findings;

    private Repositories repos;
    private IAuditLog audit;
    private IClock clock;
    private IRandom random;

    this(Repositories repos, IAuditLog audit, IClock clock, IRandom random) {
        this.repos = repos;
        this.audit = audit;
        this.clock = clock;
        this.random = random;
    }

    T get(const Principal p, string id) {
        require(p, Scope.Display);
        T r;
        if (!repo.tryGet(id, r)) throw notFound();
        return r;
    }

    T create(const Principal p, T r) {
        require(p, maintain);
        prepare(p, r, T.init);
        stampCreated(r, random, clock, p.username);
        repo.save(r);
        audit.record(p.username, T.collection ~ ".create", label(r));
        return r;
    }

    T update(const Principal p, string id, long expected, scope void delegate(ref T) @safe change) {
        require(p, maintain);
        auto old = get(p, id);
        if (old.version_ != expected) throw conflict("errorConflict");
        auto r = old;
        change(r);
        prepare(p, r, old);
        stampChanged(r, clock, p.username);
        repo.save(r);
        audit.record(p.username, T.collection ~ ".update", label(r));
        return r;
    }

    void remove(const Principal p, string id) {
        require(p, maintain);
        auto r = get(p, id);
        static if (is(T == Vulnerability)) {
            if (repos.findings.all.any!(f => f.vulnerabilityId == id)) throw conflict("errorInUse");
        } else static if (is(T == Asset)) {
            if (repos.findings.all.any!(f => f.assetId == id)) throw conflict("errorInUse");
        } else if (needsApproval(r.status)) require(p, Scope.Approve);
        repo.remove(id);
        audit.record(p.username, T.collection ~ ".delete", label(r));
    }

    private IRepository!T repo() {
        static if (is(T == Vulnerability)) return repos.vulnerabilities;
        else static if (is(T == Asset)) return repos.assets;
        else return repos.findings;
    }

    private void prepare(const Principal, ref Vulnerability v, const Vulnerability) {
        v.cveId = v.cveId.toUpper;
        complete(v);
        if (repos.vulnerabilities.all.any!(o => o.cveId == v.cveId && (o.id != v.id || !v.id.length)))
            throw conflict("errorDuplicate");
    }

    private void prepare(const Principal, ref Asset a, const Asset) {
        check(a);
    }

    private void prepare(const Principal p, ref Finding f, const Finding old) {
        if (needsApproval(f.status) || needsApproval(old.status)) require(p, Scope.Approve);
        Vulnerability v;
        Asset a;
        Checks c;
        c.that(repos.vulnerabilities.tryGet(f.vulnerabilityId, v), "vulnerabilityId", "errorRequired");
        c.that(repos.assets.tryGet(f.assetId, a), "assetId", "errorRequired");
        c.enforce();
        if (!f.dueOn.length) f.dueOn = clock.date(remediationDays(v.severity, v.exploited, a.criticality));
        check(f);
        if (repos.findings.all.any!(o => (o.id != f.id || !f.id.length)
                && o.vulnerabilityId == f.vulnerabilityId && o.assetId == f.assetId))
            throw conflict("errorDuplicate");
    }

    private string label(const Vulnerability v) { return v.cveId; }
    private string label(const Asset a) { return a.name; }
    private string label(const Finding f) {
        Vulnerability v;
        Asset a;
        repos.vulnerabilities.tryGet(f.vulnerabilityId, v);
        repos.assets.tryGet(f.assetId, a);
        return v.cveId ~ " / " ~ a.name;
    }
}
