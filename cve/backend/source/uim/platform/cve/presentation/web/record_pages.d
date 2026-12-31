module uim.platform.cve.presentation.web.record_pages;

import std.conv : to;
import std.format : format;
import std.meta : AliasSeq;
import vibe.http.router : URLRouter;
import vibe.http.server : render;
import uim.platform.cve.application.dtos;
import uim.platform.cve.domain;
import uim.platform.cve.ports.usecases : UseCases;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.web.form_mapper;
import uim.platform.cve.presentation.web.models;
import uim.platform.cve.presentation.web.pipeline;
import uim.platform.cve.presentation.web.rendering;

@safe:

/// Overview, vulnerabilities, assets and findings.
class RecordPages {
    private UseCases c;

    this(Services s, URLRouter router, WebPipeline p) {
        c = s.cases;
        router.get("/", p.handle(WebAccess.full, &overview));
        router.get("/details", p.handle(WebAccess.full, &nextDue));
        router.get("/vulnerabilities", p.handle(WebAccess.full, &vulnerabilities));
        router.get("/assets", p.handle(WebAccess.full, &assets));
        router.get("/findings", p.handle(WebAccess.full, &findings));
        static foreach (T; AliasSeq!(Vulnerability, Asset, Finding)) {
            router.get("/" ~ T.collection ~ "/new", p.handle(WebAccess.full, &showNew!T));
            router.post("/" ~ T.collection, p.handle(WebAccess.full, &create!T));
            router.get("/" ~ T.collection ~ "/:id", p.handle(WebAccess.full, &show!T));
            router.get("/" ~ T.collection ~ "/:id/details", p.handle(WebAccess.full, &details!T));
            router.put("/" ~ T.collection ~ "/:id", p.handle(WebAccess.full, &update!T));
            router.delete_("/" ~ T.collection ~ "/:id", p.handle(WebAccess.full, &remove!T));
        }
    }

    // --- Overview ------------------------------------------------------------------------------

    private void overview(ref WebContext ctx) {
        auto page = ctx.page;
        if (!ctx.principal.has(Scope.Display)) {
            // Roles without reading start at the first page they may open.
            if (page.nav.length) return ctx.res.redirect(page.nav[0].href);
            throw forbidden();
        }
        page.title = page.t("navOverview");
        auto figures = c.queries.overview(ctx.principal);
        Row[] rows;
        foreach (f; figures.next) rows ~= row(page, f);
        string mine = "/findings?status=active&search=" ~ ctx.principal.username;
        () @trusted { ctx.res.render!("overview.dt", page, figures, rows, mine, Severity, colorOf); }();
    }

    /// Right sidebar without a selection: the most urgent findings.
    private void nextDue(ref WebContext ctx) {
        DetailsView view;
        view.listTitle = ctx.page.t("nextDue");
        if (ctx.principal.has(Scope.Display))
            foreach (f; c.queries.overview(ctx.principal).next) view.list ~= row(ctx.page, f);
        sendDetails(ctx, view);
    }

    // --- Lists ---------------------------------------------------------------------------------

    private void vulnerabilities(ref WebContext ctx) {
        auto page = ctx.page;
        ListView v;
        v.path = "/vulnerabilities";
        v.headers = [page.t("vulnerability"), page.t("severity"), page.t("status"), page.t("product"), page.t("publishedOn")];
        v.filters = [
            Filter("severity", page.t("severity"), selected(optionsOf!Severity(page), ctx.query("severity"))),
            Filter("status", page.t("status"), selected(optionsOf!VulnerabilityStatus(page), ctx.query("status")))
        ];
        if (ctx.principal.has(Scope.Vulnerabilities)) v.createHref = "/vulnerabilities/new";
        sendList(ctx, page.t("navVulnerabilities"), v, c.queries.vulnerabilities(ctx.principal, ctx.query("search"),
            ctx.query("severity"), ctx.query("status")), (Vulnerability r) => row(page, r));
    }

    private void assets(ref WebContext ctx) {
        auto page = ctx.page;
        ListView v;
        v.path = "/assets";
        v.headers = [page.t("assetName"), page.t("criticality"), page.t("product"), page.t("owner")];
        if (ctx.principal.has(Scope.Assets)) v.createHref = "/assets/new";
        sendList(ctx, page.t("navAssets"), v, c.queries.assets(ctx.principal, ctx.query("search")),
            (Asset a) => row(page, a));
    }

    private void findings(ref WebContext ctx) {
        auto page = ctx.page;
        ListView v;
        v.path = "/findings";
        v.headers = [page.t("vulnerability"), page.t("severity"), page.t("assetName"), page.t("status"),
            page.t("assignee"), page.t("dueOn")];
        v.filters = [Filter("status", page.t("status"), selected(
            Option("active", page.t("filterActive")) ~ optionsOf!FindingStatus(page), ctx.query("status")))];
        if (ctx.principal.has(Scope.Findings)) v.createHref = "/findings/new";
        sendList(ctx, page.t("navFindings"), v, c.queries.findings(ctx.principal, ctx.query("search"),
            ctx.query("status"), ""), (FindingView f) => row(page, f));
    }

    private static Row row(const Page page, Vulnerability r) {
        return Row("/vulnerabilities/" ~ r.id, "/vulnerabilities/" ~ r.id ~ "/details", r.cveId, [
            Cell(r.cveId, "", r.title), severity(page, r), Cell(page.codeText(r.status), colorOf(r.status)),
            Cell(r.product), Cell(r.publishedOn)
        ]);
    }

    private static Row row(const Page page, Asset r) {
        return Row("/assets/" ~ r.id, "/assets/" ~ r.id ~ "/details", r.name, [
            Cell(r.name), Cell(page.codeText(r.criticality), colorOf(r.criticality)),
            Cell(r.product, "", r.productVersion), Cell(r.owner)
        ]);
    }

    private static Row row(const Page page, FindingView f) {
        return Row("/findings/" ~ f.finding.id, "/findings/" ~ f.finding.id ~ "/details", name(f), [
            Cell(f.vulnerability.cveId, "", f.vulnerability.title), severity(page, f.vulnerability), Cell(f.asset.name),
            Cell(page.codeText(f.finding.status), colorOf(f.finding.status)), Cell(f.finding.assignee), due(page, f)
        ]);
    }

    private static Cell severity(const Page page, const Vulnerability v) {
        return Cell(page.codeText(v.severity) ~ (v.cvssScore > 0 ? format(" %.1f", v.cvssScore) : ""),
            colorOf(v.severity), v.exploited ? page.t("exploited") : "");
    }

    private static Cell due(const Page page, const FindingView f) {
        return f.overdue ? Cell(f.finding.dueOn ~ " · " ~ page.t("overdue"), "red") : Cell(f.finding.dueOn);
    }

    private static string name(const FindingView f) { return f.vulnerability.cveId ~ " / " ~ f.asset.name; }

    // --- Forms ---------------------------------------------------------------------------------

    private static string titleOf(T)(const Page page) {
        return page.t(is(T == Vulnerability) ? "vulnerability" : is(T == Asset) ? "assetName" : "addFinding");
    }

    private enum rightFor(T) = is(T == Vulnerability) ? Scope.Vulnerabilities
        : is(T == Asset) ? Scope.Assets : Scope.Findings;

    private FormView form(T)(ref WebContext ctx, const T record) {
        const page = ctx.page;
        auto t = (string key) => page.t(key);
        FormView v;
        v.isNew = !record.id.length;
        v.path = "/" ~ T.collection ~ (v.isNew ? "" : "/" ~ record.id);
        v.back = "/" ~ T.collection;
        v.version_ = record.version_;
        v.editable = ctx.principal.has(rightFor!T);
        static if (is(T == Vulnerability)) {
            v.fields = [
                Field("cveId", t("cveId"), "text", true, "CVE-2026-12345"),
                Field("title", t("title"), "text", true),
                Field("description", t("description"), "area"),
                Field("status", t("status"), "select", true, "", optionsOf!VulnerabilityStatus(page)),
                Field("cvssVector", t("cvssVector"), "text", false, "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"),
                Field("cwe", t("cwe")),
                Field("product", t("product")),
                Field("fixedVersion", t("fixedVersion")),
                Field("publishedOn", t("publishedOn"), "date"),
                Field("reference", t("reference"), "url"),
                Field("exploited", t("exploited"), "check")
            ];
        } else static if (is(T == Asset)) {
            v.fields = [
                Field("name", t("assetName"), "text", true),
                Field("product", t("product")),
                Field("productVersion", t("productVersion")),
                Field("owner", t("owner")),
                Field("criticality", t("criticality"), "select", true, "", optionsOf!Criticality(page))
            ];
        } else {
            immutable decides = ctx.principal.has(Scope.Approve);
            v.editable = v.editable && (decides || !needsApproval(record.status));
            auto vulnerabilities = [Option("", "")], assets = [Option("", "")];
            foreach (x; c.queries.vulnerabilities(ctx.principal, "", "", ""))
                vulnerabilities ~= Option(x.id, x.cveId ~ " · " ~ x.title);
            foreach (x; c.queries.assets(ctx.principal, "")) assets ~= Option(x.id, x.name);
            v.fields = [
                Field("vulnerabilityId", t("vulnerability"), "select", true, "", vulnerabilities),
                Field("assetId", t("assetName"), "select", true, "", assets),
                Field("status", t("status"), "select", true, "", optionsOf!FindingStatus(page,
                    (s) => decides || !needsApproval(s) || s == record.status)),
                Field("assignee", t("assignee")),
                Field("dueOn", t("dueOn"), "date", false, t("dueOnHint")),
                Field("comment", t("comment"), "area")
            ];
        }
        showRecord(v.fields, record);
        if (!v.isNew && v.editable)
            v.remove = Action(v.path, "trash", t("delete"), page.t("confirmDelete", nameOf(ctx, record)));
        return v;
    }

    private string nameOf(T)(ref WebContext ctx, const T record) {
        static if (is(T == Vulnerability)) return record.cveId;
        else static if (is(T == Asset)) return record.name;
        else return name(c.queries.finding(ctx.principal, record.id));
    }

    private void showNew(T)(ref WebContext ctx) {
        if (!ctx.principal.has(rightFor!T)) throw forbidden();
        T record;
        static if (is(T == Finding)) record.vulnerabilityId = ctx.query("vulnerabilityId");
        sendForm(ctx, ctx.page.t("create") ~ ": " ~ titleOf!T(ctx.page), form(ctx, record));
    }

    private void show(T)(ref WebContext ctx) {
        auto record = c.records!T.get(ctx.principal, ctx.id);
        ctx.page.details = "/" ~ T.collection ~ "/" ~ record.id ~ "/details";
        sendForm(ctx, nameOf(ctx, record), form(ctx, record));
    }

    private void create(T)(ref WebContext ctx) {
        T record;
        auto view = form(ctx, record);
        submitForm(ctx, view, {
            readInto(ctx.req.form, view.fields, record);
            ctx.redirect("/" ~ T.collection ~ "/" ~ c.records!T.create(ctx.principal, record).id ~ "?done=saved");
        });
    }

    private void update(T)(ref WebContext ctx) {
        auto view = form(ctx, c.records!T.get(ctx.principal, ctx.id));
        submitForm(ctx, view, {
            c.records!T.update(ctx.principal, ctx.id, versionOf(ctx), (ref T r) {
                readInto(ctx.req.form, view.fields, r);
            });
            ctx.redirect(view.path ~ "?done=saved");
        });
    }

    private void remove(T)(ref WebContext ctx) {
        c.records!T.remove(ctx.principal, ctx.id);
        ctx.redirect("/" ~ T.collection ~ "?done=deleted");
    }

    // --- Right sidebar -------------------------------------------------------------------------

    private void details(T)(ref WebContext ctx) {
        const page = ctx.page;
        auto t = (string key) => page.t(key);
        auto r = c.records!T.get(ctx.principal, ctx.id);
        immutable path = "/" ~ T.collection ~ "/" ~ r.id;
        DetailsView v;
        v.title = nameOf(ctx, r);
        static if (is(T == Vulnerability)) {
            v.sub = r.title;
            v.lines = [
                Line(t("severity"), severity(page, r)), Line(t("status"), Cell(page.codeText(r.status), colorOf(r.status))),
                Line(t("cvssVector"), Cell(r.cvssVector)), Line(t("cwe"), Cell(r.cwe)), Line(t("product"), Cell(r.product)),
                Line(t("fixedVersion"), Cell(r.fixedVersion)), Line(t("publishedOn"), Cell(r.publishedOn)),
                Line(t("reference"), Cell(r.reference), r.reference), Line(t("description"), Cell(r.description))
            ];
            v.listTitle = t("navFindings");
            foreach (f; c.queries.findings(ctx.principal, "", "", r.id)) v.list ~= row(page, f);
            if (ctx.principal.has(Scope.Findings))
                v.actions ~= Action("/findings/new?vulnerabilityId=" ~ r.id, "plus", t("addFinding"));
        } else static if (is(T == Asset)) {
            v.lines = [
                Line(t("criticality"), Cell(page.codeText(r.criticality), colorOf(r.criticality))),
                Line(t("product"), Cell(r.product)), Line(t("productVersion"), Cell(r.productVersion)),
                Line(t("owner"), Cell(r.owner))
            ];
            v.listTitle = t("navFindings");
            foreach (f; c.queries.findings(ctx.principal, "", "", "")) if (f.asset.id == r.id) v.list ~= row(page, f);
        } else {
            auto f = c.queries.finding(ctx.principal, r.id);
            v.sub = f.vulnerability.title;
            v.lines = [
                Line(t("severity"), severity(page, f.vulnerability)),
                Line(t("status"), Cell(page.codeText(r.status), colorOf(r.status))), Line(t("dueOn"), due(page, f)),
                Line(t("assignee"), Cell(r.assignee)), Line(t("comment"), Cell(r.comment)),
                Line(t("vulnerability"), Cell(f.vulnerability.cveId), "/vulnerabilities/" ~ r.vulnerabilityId),
                Line(t("assetName"), Cell(f.asset.name), "/assets/" ~ r.assetId)
            ];
        }
        v.lines ~= Line(t("lastChanged"), Cell(timeText(r.modifiedAt), "", r.modifiedBy));
        if (ctx.principal.has(rightFor!T)) v.actions = Action(path, "pencil", t("edit")) ~ v.actions;
        sendDetails(ctx, v);
    }
}

package void sendDetails(ref WebContext ctx, DetailsView view) {
    auto page = ctx.page;
    () @trusted { ctx.res.render!("details.dt", page, view); }();
}
