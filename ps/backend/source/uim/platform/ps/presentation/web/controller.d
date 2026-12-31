/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.presentation.web.controller;

import std.algorithm.comparison : max, min;
import std.algorithm.iteration : map;
import std.algorithm.searching : canFind;
import std.algorithm.sorting : sort;
import std.array : join;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import std.traits : EnumMembers, FieldNameTuple, Unqual;
import vibe.core.log : logError;
import vibe.data.json : Json;
import vibe.http.common : HTTPMethod;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.ps.application;
import uim.platform.ps.domain;
import uim.platform.ps.infrastructure.container : Container;
import uim.platform.ps.ports;
import uim.platform.ps.presentation.web.forms;
import uim.platform.ps.presentation.web.models;
import uim.platform.ps.presentation.web.session;

@safe:

/// Server-side rendered web interface (tabler.io + htmx, Diet templates from views/), mounted under /ui.
/// A driving adapter like the REST API: it calls the same use cases with the principal of the signed-in user and
/// contains no business rules. What it hides is also refused by the use cases.
///
///   GET  /ui/login, POST /ui/login, POST /ui/logout
///   GET  /ui/                          launchpad
///   GET  /ui/search?q=                 central search
///   GET  /ui/notifications             inbox and attention items; POST read-all, dismiss-all, <id>/open, <id>/dismiss
///   GET  /ui/profile                   own profile; POST → save; POST /ui/profile/password
///   GET  /ui/settings                  language and theme; POST → save
///   GET  /ui/help                      help topics
///   GET  /ui/static/<file>             stylesheet and script (embedded)
///   GET  /ui/projects/<id>/structure   project structure
///   GET  /ui/projects/<id>/costs       cost report
///   GET  /ui/<set>                     list report (htmx: rows only)
///   GET  /ui/<set>/new                 create form; POST → create
///   GET  /ui/<set>/<id>                object page; POST → change; POST /ui/<set>/<id>/delete
class WebController {
    enum basePath = "/ui";
    enum pageSize = 25;

    private Container c;
    private WebSessions sessions;
    private Json[string] metadata;

    this(Container container) {
        this.c = container;
        this.sessions = WebSessions(container);
        static foreach (T; BusinessEntities) metadata[T.entitySet] = entityMetadata!T();
    }

    void registerRoutes(URLRouter router) {
        router.get(basePath, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect(basePath ~ "/"); });
        router.get(basePath ~ "/static/:file", &asset);
        router.get(basePath ~ "/login", guarded(&loginPage));
        router.post(basePath ~ "/login", guarded(&loginSubmit));
        router.post(basePath ~ "/logout", secured(&logout));
        router.get(basePath ~ "/", secured(&dashboard));
        router.get(basePath ~ "/help", secured(&help));
        router.get(basePath ~ "/search", secured(&search));
        router.get(basePath ~ "/notifications", secured(&notifications));
        router.post(basePath ~ "/notifications/read-all", secured(&readAll));
        router.post(basePath ~ "/notifications/dismiss-all", secured(&dismissAll));
        router.post(basePath ~ "/notifications/:id/open", secured(&openNotification));
        router.post(basePath ~ "/notifications/:id/dismiss", secured(&dismissNotification));
        router.get(basePath ~ "/profile", secured(&profile));
        router.post(basePath ~ "/profile", secured(&saveProfile));
        router.post(basePath ~ "/profile/password", secured(&changePassword));
        router.get(basePath ~ "/settings", secured(&settings));
        router.post(basePath ~ "/settings", secured(&saveSettings));
        router.get(basePath ~ "/projects/:id/structure", secured(&structure));
        router.get(basePath ~ "/projects/:id/costs", secured(&costs));
        static foreach (T; BusinessEntities) registerEntity!T(router);
        // Unknown pages must not reach the static files of the Fiori app.
        router.any(basePath ~ "/*", secured((ref WebRequest w) @safe {
            throw new PsException(ErrorKind.notFound, "notFound.text");
        }));
    }

    private void registerEntity(T)(URLRouter router) {
        enum path = basePath ~ "/" ~ T.entitySet;
        router.get(path, secured((ref WebRequest w) @safe { list!T(w); }));
        router.get(path ~ "/new", secured((ref WebRequest w) @safe { newForm!T(w); }));
        router.post(path ~ "/new", secured((ref WebRequest w) @safe { create!T(w); }));
        router.get(path ~ "/:id", secured((ref WebRequest w) @safe { objectPage!T(w); }));
        router.post(path ~ "/:id", secured((ref WebRequest w) @safe { change!T(w); }));
        router.post(path ~ "/:id/delete", secured((ref WebRequest w) @safe { remove!T(w); }));
    }

    // ------------------------------------------------------------------------------------------------------------
    // Request pipeline
    // ------------------------------------------------------------------------------------------------------------

    /// Security headers, language and error pages around every page; also the ones without sign-in.
    private HTTPServerRequestDelegate guarded(void delegate(ref WebRequest) @safe handler) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            applyHeaders(res);
            WebRequest w;
            w.req = req;
            w.res = res;
            try {
                if (cookieWithheld(req)) {
                    reload(req, res);
                    return;
                }
                w.lang = sessions.language(req);
                handler(w);
            } catch (AuthenticationException e) {
                sessions.end(req, res);
                redirectToLogin(req, res);
            } catch (PsException e) {
                renderError(w, statusOf(e.kind), "ui.error." ~ e.kind.to!string, message(w.lang, e));
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                if (!res.headerWritten)
                    renderError(w, 500, "ui.error.internal", c.messages.text(w.lang, "error.internal"));
            }
        };
    }

    /// Page for signed-in users: session, CSRF check on POST, shell data.
    private HTTPServerRequestDelegate secured(void delegate(ref WebRequest) @safe handler) {
        return guarded((ref WebRequest w) @safe {
            w.principal = sessions.principal(w.req, w.res);
            if (!w.principal.authenticated) {
                redirectToLogin(w.req, w.res);
                return;
            }
            applyRequestedLanguage(w);
            w.page = pageFor(w);
            if (w.req.method != HTTPMethod.GET && w.req.method != HTTPMethod.HEAD && !sessions.checkCsrf(w.req))
                throw new PsException(ErrorKind.forbidden, "ui.formExpired");
            handler(w);
        });
    }

    /// A language in the URL wins and is kept for the session.
    private void applyRequestedLanguage(ref WebRequest w) {
        auto requested = sessions.requestedLanguage(w.req);
        if (!requested.length) return;
        sessions.setLanguage(w.req, requested);
        w.lang = requested;
    }

    /// The browser withholds the SameSite=Strict cookie when a link on another site leads here. Answering with the
    /// sign-in page would replace the session of a signed-in user, so the page is loaded once more from here.
    private bool cookieWithheld(HTTPServerRequest req) {
        return c.tokens.canIssue && req.method == HTTPMethod.GET && !req.session
            && req.headers.get("Sec-Fetch-Site", "") == "cross-site" && !req.cookies.get(sessionCookie, "").length;
    }

    private static void reload(HTTPServerRequest req, HTTPServerResponse res) {
        import vibe.textfilter.html : htmlAttribEscape;

        auto target = safeLocalPath(req.requestURI);
        res.writeBody(`<!DOCTYPE html><html><head><meta http-equiv="refresh" content="0;url=` ~ htmlAttribEscape(target)
            ~ `"><title>PS</title></head><body></body></html>`, "text/html; charset=UTF-8");
    }

    private WebPage pageFor(ref WebRequest w) {
        WebPage p;
        p.lang = w.lang;
        p.tr = translator(w.lang);
        p.userName = w.principal.username;
        p.displayName = w.principal.displayName.length ? w.principal.displayName : w.principal.username;
        p.initials = initialsOf(p.displayName);
        p.roles = w.principal.roles.map!(r => p.role(r)).join(", ");
        p.tenant = c.tenantDirectory.nameOf(w.principal.tenantId);
        p.administrates = w.principal.has(Scope.Admin) || w.principal.has(Scope.TenantAdmin);
        p.csrf = sessions.ensureCsrf(w.req, w.res);
        p.theme = sessions.theme(w.req);
        // Not for table updates, which do not show it.
        if (!isHtmx(w.req)) sessions.takeFlash(w.req, p.flashType, p.flashText);
        p.unread = c.notifications.unreadCount(w.principal);
        // The language switch posts from a page that may itself be the answer to a POST: then back to the launchpad.
        if (w.req.method == HTTPMethod.GET)
            p.currentUrl = safeLocalPath(withQueryParam(withQueryParam(w.req.requestURI, "lang", ""), "sap-language", ""));

        immutable path = w.req.requestPath.toString;
        immutable current = pageKey(path);
        p.home = path == basePath ~ "/";
        if (!isHtmx(w.req)) p.helpTopics = helpTopics(p, helpTopicsOf(current, path != basePath ~ "/" ~ current));
        static foreach (T; BusinessEntities)
            p.nav ~= NavItem(basePath ~ "/" ~ T.entitySet, p.entity(T.entitySet), tablerIcon(T.icon),
                p.t(navGroup(T.entitySet)), current == T.entitySet);
        return p;
    }

    private Translator translator(string lang) {
        auto messages = c.messages;
        return (string key, string fallback, const(string)[] args) @safe => messages.textOr(lang, key, fallback, args);
    }

    private static void applyHeaders(HTTPServerResponse res) {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "SAMEORIGIN";
        res.headers["Referrer-Policy"] = "same-origin";
        res.headers["Cache-Control"] = "no-store";
        // Only the versions named in head.dt and layout.dt; no inline scripts.
        enum cdn = "https://cdn.jsdelivr.net/npm/";
        res.headers["Content-Security-Policy"] = "default-src 'none'; "
            ~ "script-src 'self' " ~ cdn ~ "@tabler/core@1.0.0/dist/ " ~ cdn ~ "htmx.org@2.0.4/dist/; "
            ~ "style-src 'self' 'unsafe-inline' " ~ cdn ~ "@tabler/core@1.0.0/dist/ " ~ cdn ~ "@tabler/icons-webfont@3.19.0/dist/; "
            ~ "font-src " ~ cdn ~ "@tabler/icons-webfont@3.19.0/dist/; "
            ~ "img-src 'self' data:; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'self'";
    }

    private static bool isHtmx(HTTPServerRequest req) {
        return req.headers.get("HX-Request", "") == "true" && req.headers.get("HX-History-Restore-Request", "") != "true";
    }

    private static void redirectToLogin(HTTPServerRequest req, HTTPServerResponse res) {
        enum login = basePath ~ "/login";
        if (isHtmx(req)) {
            // A redirect would be inserted into the table; htmx opens the sign-in page instead.
            res.headers["HX-Redirect"] = login;
            res.writeBody("", "text/plain");
        } else if (req.method == HTTPMethod.GET && pageKey(req.requestPath.toString) != "login")
            res.redirect(login ~ "?next=" ~ urlEncode(req.requestURI));
        else
            res.redirect(login);
    }

    private string message(string lang, PsException e) {
        return c.messages.text(lang, e.messageKey, e.args);
    }

    private static int statusOf(ErrorKind kind) pure {
        final switch (kind) {
        case ErrorKind.validation: return 400;
        case ErrorKind.unauthenticated: return 401;
        case ErrorKind.forbidden: return 403;
        case ErrorKind.notFound: return 404;
        case ErrorKind.conflict: return 409;
        case ErrorKind.locked: return 423;
        case ErrorKind.unavailable: return 503;
        }
    }

    private void renderError(ref WebRequest w, int status, string titleKey, string text) {
        auto page = w.page;
        if (page.tr is null) {
            page.lang = w.lang;
            page.tr = translator(w.lang);
        }
        page.title = page.t(titleKey);
        w.res.statusCode = status;
        (() @trusted => w.res.render!("error.dt", page, status, text))();
    }

    /// Localized field errors; errors without a field go to `general`.
    private string[string] fieldErrors(string lang, PsException e, ref string[] general) {
        string[string] result;
        foreach (f; e.fieldErrors) {
            auto text = c.messages.text(lang, f.messageKey, f.args);
            if (!f.field.length) general ~= text;
            else result[f.field] = f.field in result ? result[f.field] ~ " " ~ text : text;
        }
        return result;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Sign-in and sign-out
    // ------------------------------------------------------------------------------------------------------------

    private void loginPage(ref WebRequest w) {
        auto next = safeLocalPath(w.req.query.get("next", ""));
        Principal p;
        try
            p = sessions.principal(w.req, w.res);
        catch (AuthenticationException)
            sessions.end(w.req, w.res);
        if (p.authenticated) {
            w.res.redirect(next);
            return;
        }
        sessions.ensureCsrf(w.req, w.res);      // also the session that keeps the language
        applyRequestedLanguage(w);
        renderLogin(w, "", "", next, "");
    }

    private void loginSubmit(ref WebRequest w) {
        auto form = w.req.form;
        auto username = form.get("username", "").strip;
        auto tenant = form.get("tenant", "").strip.toLower;
        auto next = safeLocalPath(form.get("next", ""));
        if (!sessions.checkCsrf(w.req)) {
            w.res.statusCode = 403;
            renderLogin(w, tenant, username, next, c.messages.text(w.lang, "ui.formExpired"));
            return;
        }
        try {
            auto result = c.authentication.login(tenant, username, form.get("password", ""));
            // A language chosen on the sign-in page wins over the one in the profile.
            auto chosen = sessions.chosenLanguage(w.req);
            sessions.begin(w.req, w.res, result.token.token, chosen.length ? chosen : result.user.language);
            w.res.redirect(next);
        } catch (PsException e) {
            if (e.kind != ErrorKind.unauthenticated && e.kind != ErrorKind.locked) throw e;
            w.res.statusCode = statusOf(e.kind);
            renderLogin(w, tenant, username, next, message(w.lang, e));
        }
    }

    private void renderLogin(ref WebRequest w, string tenant, string username, string next, string error) {
        WebPage page;
        page.lang = w.lang;
        page.tr = translator(w.lang);
        page.csrf = sessions.ensureCsrf(w.req, w.res);
        auto localLogin = c.tokens.canIssue;
        (() @trusted => w.res.render!("login.dt", page, tenant, username, next, error, localLogin))();
    }

    private void logout(ref WebRequest w) {
        c.authentication.logout(w.principal);
        sessions.end(w.req, w.res);
        // XSUAA: the approuter ends its own session (logoutEndpoint in xs-app.json).
        w.res.redirect(c.tokens.canIssue ? basePath ~ "/login" : "/do/logout");
    }

    // ------------------------------------------------------------------------------------------------------------
    // Launchpad
    // ------------------------------------------------------------------------------------------------------------

    private static string hrefOf(string entitySet, string id = "") {
        return basePath ~ "/" ~ entitySet ~ (id.length ? "/" ~ urlEncode(id) : "");
    }

    private void dashboard(ref WebRequest w) @trusted {
        auto o = c.overview.overview(w.principal);
        auto page = w.page;
        DashboardView v;
        v.generatedAt = page.time(str(o, "generatedAt"));
        v.alerts = alertsOf(page, o["alerts"], true);

        auto m = o["metrics"];
        long count(string key) { return m[key].get!long; }
        void kpi(string key, string metric, string note, string href, bool critical = false) {
            v.kpis ~= KpiView(page.t("kpi." ~ key), page.number(count(metric)), note, basePath ~ href, critical && count(metric) > 0);
        }
        kpi("projects", "activeProjects", page.t("kpi.released", count("releasedProjects").to!string), "/projects");
        kpi("overdue", "overdueProjects", page.t("kpi.averageProgress", page.percent(m["averageProgress"].to!double)),
            "/projects?overdue=true", true);
        kpi("activities", "openActivities", page.t("kpi.overdueCount", count("overdueActivities").to!string), "/network-activities");
        kpi("milestones", "openMilestones", page.t("kpi.overdueCount", count("overdueMilestones").to!string),
            "/milestones?isReached=false");
        kpi("exceeded", "budgetExceeded", page.t("kpi.critical", o["alerts"]["budgetCritical"].get!long.to!string),
            "/projects?budgetHealth=exceeded", true);

        foreach (f; o["finances"].byValue) {
            immutable currency = str(f, "currency");
            string money(string key) { return page.amount(f[key].to!double) ~ " " ~ currency; }
            immutable usage = f["usage"].to!double;
            v.finances ~= FinanceView(currency, page.t("launchpad.financeProjects", str(f, "projects")), money("budget"),
                money("planned"), money("actual"), money("committed"), page.percent(usage), barWidth(usage), usageColor(usage));
        }
        foreach (a; o["approvals"].byValue) {
            immutable set = str(a, "entitySet"), status = str(a, "status");
            v.decisions ~= LineView(hrefOf(set, str(a, "id")), str(a, "number"),
                page.entityOne(set) ~ " · " ~ str(a, "name"), page.t("launchpad.waiting", str(a, "waitingDays")),
                page.value(set == Project.entitySet ? "ProjectStatus" : "BudgetStatus", status), statusColor(status));
        }
        foreach (h; o["hotspots"].byValue) {
            immutable health = str(h, "budgetHealth");
            immutable overdue = flag(h, "overdue");
            immutable atRisk = health == "warning" || health == "exceeded";
            v.hotspots ~= LineView(hrefOf(Project.entitySet, str(h, "projectId")), str(h, "projectDefinition"), str(h, "name"),
                page.percent(h["budgetUsage"].to!double) ~ " " ~ page.t("launchpad.ofBudget"),
                atRisk ? page.value("BudgetHealth", health) : page.t("detail.overdue"),
                atRisk ? statusColor(health) : (overdue ? "red" : "secondary"));
        }
        foreach (x; o["milestones"].byValue) {
            immutable billing = x["billingAmount"].to!double;
            v.milestones ~= LineView(hrefOf(Milestone.entitySet, str(x, "id")), str(x, "name"), str(x, "project"),
                page.date(str(x, "plannedDate")) ~ (billing > 0 ? " · " ~ page.amount(billing) ~ " " ~ str(x, "currency") : ""),
                flag(x, "overdue") ? page.t("detail.overdue") : "", "red");
        }
        foreach (t; o["tiles"].byValue) {
            immutable set = str(t, "entitySet");
            v.tiles ~= TileView(page.entity(set), page.t("entity." ~ set ~ ".description"), tablerIcon(str(t, "icon")),
                hrefOf(set), t["total"].get!long);
        }
        page.title = page.t("launchpad.title");
        page.pretitle = page.tenant;
        w.res.render!("dashboard.dt", page, v);
    }

    /// Situations that need attention and have a count, most severe first.
    private static AlertView[] alertsOf(ref WebPage page, Json counts, bool informational) @trusted {
        AlertView[] result;
        foreach (x; attentionCatalog) {
            immutable n = counts[x.key].get!long;
            if (n <= 0 || (!informational && x.severity == "Information")) continue;
            string[] query;
            if (x.status.length) query ~= "status=" ~ x.status;
            if (x.filter.length) query ~= x.filter;
            result ~= AlertView(page.t("alerts." ~ x.key, n.to!string), tablerIcon(x.icon), severityColor(x.severity),
                hrefOf(x.entitySet) ~ (query.length ? "?" ~ query.join("&") : ""));
        }
        return result;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Search, notifications, help
    // ------------------------------------------------------------------------------------------------------------

    private void search(ref WebRequest w) @trusted {
        enum maxHits = 8;
        auto page = w.page;
        SearchView v;
        v.query = w.req.query.get("q", "").strip;
        auto result = c.search.search(w.principal, v.query, maxHits);
        v.total = cast(size_t) result["total"].get!long;
        foreach (g; result["groups"].byValue) {
            immutable set = str(g, "entitySet");
            immutable statusType = str(metadata[set], "statusEnum");
            SearchGroup sg;
            sg.label = page.entity(set);
            sg.icon = tablerIcon(str(g, "icon"));
            sg.total = cast(size_t) g["total"].get!long;
            sg.moreHref = hrefOf(set) ~ "?search=" ~ urlEncode(v.query);
            foreach (hit; g["items"].byValue) {
                immutable status = str(hit, "status");
                sg.hits ~= SearchHit(hrefOf(set, str(hit, "id")), str(hit, "title"), page.value(statusType, status), statusColor(status));
            }
            v.groups ~= sg;
        }
        page.search = v.query;
        page.title = page.t("search.title");
        w.res.render!("search.dt", page, v);
    }

    private void notifications(ref WebRequest w) @trusted {
        auto page = w.page;
        auto messages = c.messages;
        auto lang = w.lang;
        auto inbox = c.notifications.inbox(w.principal,
            (string key, const string[] args) @safe => messages.text(lang, key, args));
        NotificationsView v;
        v.unread = inbox["unread"].get!long;
        foreach (n; inbox["items"].byValue) {
            immutable severity = str(n, "severity");
            immutable icon = severity == "Error" || severity == "Warning" ? "alert-triangle"
                : (severity == "Success" ? "circle-check" : "info-circle");
            v.items ~= NotificationRow(str(n, "id"), str(n, "title"), page.time(str(n, "createdAt")),
                str(n, "actor") == systemActor ? page.t("notifications.system") : str(n, "actor"), icon, severityColor(severity),
                flag(n, "read"), (str(n, "entitySet") in metadata) !is null && str(n, "entityId").length > 0);
        }
        v.attention = alertsOf(page, c.overview.overview(w.principal)["alerts"], false);
        page.title = page.t("notifications.title");
        w.res.render!("notifications.dt", page, v);
    }

    /// Marks a notification as read and opens its object.
    private void openNotification(ref WebRequest w) @trusted {
        immutable id = w.req.params["id"];
        c.notifications.markRead(w.principal, id);
        foreach (n; c.notifications.inbox(w.principal, null, size_t.max)["items"].byValue)
            if (str(n, "id") == id && str(n, "entitySet") in metadata && str(n, "entityId").length) {
                w.res.redirect(hrefOf(str(n, "entitySet"), str(n, "entityId")));
                return;
            }
        w.res.redirect(basePath ~ "/notifications");
    }

    private void readAll(ref WebRequest w) {
        c.notifications.markAllRead(w.principal);
        w.res.redirect(basePath ~ "/notifications");
    }

    private void dismissNotification(ref WebRequest w) {
        c.notifications.dismiss(w.principal, w.req.params["id"]);
        w.res.redirect(basePath ~ "/notifications");
    }

    private void dismissAll(ref WebRequest w) {
        c.notifications.dismissAll(w.principal);
        w.res.redirect(basePath ~ "/notifications");
    }

    private void help(ref WebRequest w) @trusted {
        auto page = w.page;
        HelpTopic[] v;
        foreach (t; helpTopicIndex) v ~= helpTopic(page, t[0], t[1]);
        page.title = page.t("help.title");
        w.res.render!("help.dt", page, v);
    }

    /// Stylesheet and script, embedded at compile time from public/.
    private static void asset(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        res.headers["Cache-Control"] = "no-cache";      // a new build must not be masked by an old copy
        switch (req.params["file"]) {
        case "ps.css": res.writeBody(import("ps.css"), "text/css; charset=utf-8"); break;
        case "ps.js": res.writeBody(import("ps.js"), "text/javascript; charset=utf-8"); break;
        default:
            res.statusCode = 404;
            res.writeBody("not found", "text/plain");
        }
    }

    // ------------------------------------------------------------------------------------------------------------
    // Profile and settings
    // ------------------------------------------------------------------------------------------------------------

    private void profile(ref WebRequest w) {
        renderProfile(w, profileOf(w));
    }

    private ProfileView profileOf(ref WebRequest w) {
        ProfileView v;
        v.userName = w.principal.username;
        v.displayName = w.page.displayName;
        foreach (r; w.principal.roles) v.roles ~= w.page.role(r);
        foreach (s; w.principal.scopes)
            v.scopes ~= [w.page.t("scope." ~ s.to!string), w.page.t("scopeHint." ~ s.to!string)];
        User user;
        v.localUser = c.authentication.tryProfile(w.principal, user);
        if (v.localUser) {
            v.email = user.email;
            v.language = user.language;
            v.lastLoginAt = w.page.time(user.lastLoginAt);
            v.passwordChangedAt = w.page.time(user.passwordChangedAt);
        }
        return v;
    }

    private void renderProfile(ref WebRequest w, ProfileView v) @trusted {
        auto page = w.page;
        page.title = page.t("profile.title");
        w.res.render!("profile.dt", page, v);
    }

    private void saveProfile(ref WebRequest w) {
        auto form = w.req.form;
        immutable name = form.get("displayName", ""), email = form.get("email", ""), language = form.get("language", "");
        User user;
        try {
            if (!c.authentication.updateProfile(w.principal, name, email, language, user))
                throw new ConflictException("error.profileExternal");
        } catch (ValidationException e) {
            auto v = profileOf(w);
            v.displayName = name;
            v.email = email;
            v.fieldErrors = fieldErrors(w.lang, e, v.errors);
            w.res.statusCode = 400;
            renderProfile(w, v);
            return;
        }
        sessions.setLanguage(w.req, user.language);
        sessions.flash(w.req, "success", c.messages.text(sessions.language(w.req), "profile.saved"));
        w.res.redirect(basePath ~ "/profile");
    }

    private void changePassword(ref WebRequest w) {
        auto form = w.req.form;
        auto v = profileOf(w);
        immutable next = form.get("newPassword", "");
        if (next != form.get("confirmPassword", ""))
            v.fieldErrors["confirmPassword"] = w.page.t("password.mismatch");
        else
            try {
                c.authentication.changePassword(w.principal, form.get("currentPassword", ""), next);
                sessions.flash(w.req, "success", w.page.t("password.changed"));
                w.res.redirect(basePath ~ "/profile");
                return;
            } catch (ValidationException e) {
                v.fieldErrors = fieldErrors(w.lang, e, v.errors);
                // the password policy reports on "password"
                if (auto text = "password" in v.fieldErrors) v.fieldErrors["newPassword"] = *text;
            }
        w.res.statusCode = 400;
        renderProfile(w, v);
    }

    private void settings(ref WebRequest w) @trusted {
        auto page = w.page;
        auto v = SettingsView(sessions.chosenLanguage(w.req), page.theme);
        page.title = page.t("settings.title");
        w.res.render!("settings.dt", page, v);
    }

    /// Saves language and theme. The language also becomes the preference in the profile. Used by the settings page
    /// and by the languages in the user menu (with `next`).
    private void saveSettings(ref WebRequest w) {
        auto form = w.req.form;
        if (auto language = "language" in form) {
            c.authentication.updatePreferences(w.principal, *language);
            sessions.setLanguage(w.req, *language);
        }
        if (auto theme = "theme" in form) sessions.setTheme(w.req, *theme);
        if (auto next = "next" in form) {
            w.res.redirect(safeLocalPath(*next));
            return;
        }
        sessions.flash(w.req, "success", c.messages.text(sessions.language(w.req), "ui.settingsSaved"));
        w.res.redirect(basePath ~ "/settings");
    }

    // ------------------------------------------------------------------------------------------------------------
    // Project structure and cost report
    // ------------------------------------------------------------------------------------------------------------

    private void structure(ref WebRequest w) @trusted {
        auto page = w.page;
        immutable id = w.req.params["id"];
        auto s = c.operations.structure(w.principal, id);
        auto project = c.useCase!Project.get(w.principal, id);
        StructureView v;
        v.projectHref = hrefOf(Project.entitySet, id);
        v.costsHref = v.projectHref ~ "/costs";
        v.currency = str(s, "currency");
        if (!PsEngine.isFrozen(project.status) && w.principal.has(Scope.Edit)) {
            v.addElementHref = hrefOf(WBSElement.entitySet) ~ "/new?projectId=" ~ urlEncode(id);
            v.addActivityHref = hrefOf(NetworkActivity.entitySet) ~ "/new?projectId=" ~ urlEncode(id);
        }
        foreach (e; s["entries"].byValue) {
            immutable set = str(e, "entitySet"), status = str(e, "status");
            StructureRow r;
            r.href = hrefOf(set, str(e, "id"));
            r.icon = tablerIcon(str(metadata[set], "icon"));
            r.kind = page.entityOne(set);
            r.number = str(e, "number");
            r.name = str(e, "name");
            r.depth = e["depth"].get!long;
            r.status = status == "reached" ? page.t("action.reach") : page.value(str(metadata[set], "statusEnum"), status);
            r.statusColor = statusColor(status);
            r.start = page.date(str(e, "plannedStartDate"));
            r.finish = page.date(str(e, "plannedFinishDate"));
            r.overdue = flag(e, "overdue");
            r.percent = barWidth(e["progress"].to!double);
            r.progress = page.percent(e["progress"].to!double);
            if (set != Milestone.entitySet) {
                r.plannedCost = page.amount(e["plannedCost"].to!double);
                r.actualCost = page.amount(e["actualCost"].to!double);
            }
            v.rows ~= r;
        }
        page.title = str(s, "number") ~ " · " ~ str(s, "name");
        page.pretitle = page.t("insight.structure", str(s, "count"));
        page.helpTopics = helpTopics(page, ["structure", "activities", "milestones"]);
        w.res.render!("project_structure.dt", page, v);
    }

    private void costs(ref WebRequest w) @trusted {
        auto page = w.page;
        immutable id = w.req.params["id"];
        auto r = c.operations.costReport(w.principal, id);
        auto project = c.useCase!Project.get(w.principal, id);
        string money(Json j, string key) { return page.amount(j[key].to!double); }

        CostsView v;
        v.projectHref = hrefOf(Project.entitySet, id);
        v.structureHref = v.projectHref ~ "/structure";
        v.currency = str(r, "currency");
        foreach (f; [["totalBudget", "budget"], ["plannedCost", "planned"], ["actualCost", "actual"],
                ["committedCost", "committed"], ["availableBudget", "available"]])
            v.figures ~= [page.field(f[0]), money(r, f[1])];
        immutable usage = r["usage"].to!double;
        v.usage = page.percent(usage);
        v.percent = barWidth(usage);
        v.health = page.value("BudgetHealth", str(r, "health"));
        v.healthColor = statusColor(str(r, "health"));
        foreach (x; r["categories"].byValue) {
            immutable category = str(x, "costCategory");
            v.categories ~= CostRow(hrefOf(ProjectCost.entitySet) ~ "?projectId=" ~ urlEncode(id) ~ "&costCategory=" ~ category,
                page.value("CostCategory", category),
                [money(x, "planned"), money(x, "actual"), money(x, "committed"), money(x, "remaining")]);
        }
        foreach (b; r["budgets"].byValue) {
            immutable wbs = str(b, "wbsCode"), year = str(b, "fiscalYear"), status = str(b, "status");
            v.budgets ~= CostRow(hrefOf(ProjectBudget.entitySet, str(b, "id")),
                (wbs.length ? wbs : page.t("insight.wholeProject")) ~ (year.length ? " · " ~ year : ""),
                [money(b, "current"), money(b, "assigned"), money(b, "available")],
                page.value("BudgetStatus", status), statusColor(status));
        }
        page.title = project.projectDefinition ~ " · " ~ project.name;
        page.pretitle = page.t("insight.costReport");
        page.helpTopics = helpTopics(page, ["costs", "budgets"]);
        w.res.render!("project_costs.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // List report
    // ------------------------------------------------------------------------------------------------------------

    private void list(T)(ref WebRequest w) @trusted {
        enum path = basePath ~ "/" ~ T.entitySet;
        auto uc = c.useCase!T;
        auto meta = metadata[T.entitySet];
        auto query = w.req.query;
        ListQuery q;
        q.search = query.get("search", "").strip;
        q.status = query.get("status", "");
        q.orderBy = hasField!T(query.get("sort", "")) ? query["sort"] : "";
        q.descending = query.get("dir", "") == "desc";
        q.top = pageSize;
        // Field filters of deep links, e.g. /ui/projects?overdue=true.
        static foreach (name; FieldNameTuple!T)
            static if (name != "status" && name != "tenantId")
                if (auto f = jsonName(name) in query)
                    if ((*f).length) q.filters[jsonName(name)] = *f;
        try q.skip = query.get("skip", "0").to!size_t;
        catch (ConvException) q.skip = 0;

        auto result = uc.list(w.principal, q);
        if (q.skip > 0 && q.skip >= result.total) {     // page of an earlier, longer result
            q.skip = 0;
            result = uc.list(w.principal, q);
        }

        ListView v;
        v.entitySet = T.entitySet;
        v.label = w.page.entity(T.entitySet);
        v.icon = tablerIcon(T.icon);
        v.basePath = path;
        v.search = q.search;
        v.status = q.status;
        v.total = result.total;
        v.from = result.total ? q.skip + 1 : 0;
        v.to = q.skip + result.items.length;
        if (w.principal.has(createScopeOf!T)) {
            v.createHref = path ~ "/new";
            if (auto project = "projectId" in q.filters) v.createHref ~= "?projectId=" ~ urlEncode(*project);
        }
        static if (__traits(hasMember, T, "status")) {
            alias S = typeof(T.status);
            static foreach (m; EnumMembers!S) v.statuses ~= Option(jsonName(m.to!string), w.page.value(S.stringof, jsonName(m.to!string)));
        }

        string link(string sort, bool desc, size_t skip) {
            string[] parts;
            if (q.search.length) parts ~= "search=" ~ urlEncode(q.search);
            if (q.status.length) parts ~= "status=" ~ urlEncode(q.status);
            foreach (k, f; q.filters) parts ~= k ~ "=" ~ urlEncode(f);
            if (sort.length) parts ~= "sort=" ~ urlEncode(sort) ~ (desc ? "&dir=desc" : "");
            if (skip) parts ~= "skip=" ~ skip.to!string;
            return path ~ (parts.length ? "?" ~ parts.join("&") : "");
        }

        string[string][string] labels;      // entity set → key → label, loaded once per list
        string refLabel(string set, string id) {
            if (set !in labels) {
                labels[set] = null;
                foreach (o; options(w.principal, set, "")) labels[set][o.value] = o.label;
            }
            return labels[set].get(id, id);
        }

        foreach (f; meta["fields"].byValue) {
            immutable name = str(f, "name");
            if (auto value = name in q.filters) {
                immutable text = "ref" in f ? refLabel(str(f, "ref"), *value) : displayValue(w.page, f, *value);
                v.filters ~= FilterView(name, *value, w.page.field(name) ~ ": " ~ text,
                    withQueryParam(link(q.orderBy, q.descending, 0), name, ""));
            }
            if (!flag(f, "column")) continue;
            immutable sorted = q.orderBy == name;
            v.headers ~= SortLink(w.page.field(name), link(name, sorted && !q.descending, 0),
                sorted ? (q.descending ? "desc" : "asc") : "", isNumeric(f));
        }

        foreach (ref item; result.items) {
            auto j = toJson(item);
            auto row = RowView(item.id, hrefOf(T.entitySet, item.id));
            foreach (f; meta["fields"].byValue) {
                if (!flag(f, "column")) continue;
                immutable name = str(f, "name"), raw = str(j, name), refSet = str(f, "ref");
                CellView cell;
                cell.numeric = isNumeric(f);
                if (refSet.length && raw.length) {
                    cell.text = refLabel(refSet, raw);
                    cell.href = hrefOf(refSet, raw);
                } else
                    cell.text = displayValue(w.page, f, raw);
                if (name == "status" || name == "budgetHealth") cell.badge = statusColor(raw);
                row.cells ~= cell;
            }
            v.rows ~= row;
        }

        immutable pages = (result.total + pageSize - 1) / pageSize, current = q.skip / pageSize;
        if (pages > 1) {
            v.pages ~= PageLink("‹", link(q.orderBy, q.descending, current ? (current - 1) * pageSize : 0), false, current == 0);
            immutable last = min(pages, max(current + 3, cast(size_t) 5));
            foreach (p; last > 5 ? last - 5 : 0 .. last)
                v.pages ~= PageLink((p + 1).to!string, link(q.orderBy, q.descending, p * pageSize), p == current, false);
            v.pages ~= PageLink("›", link(q.orderBy, q.descending, min(current + 1, pages - 1) * pageSize), false, current + 1 >= pages);
        }
        renderList(w, v);
    }

    private static bool isNumeric(Json f) {
        immutable type = str(f, "type");
        return type == "number" || type == "integer";
    }

    private void renderList(ref WebRequest w, ListView v) @trusted {
        auto page = w.page;
        page.title = v.label;
        page.pretitle = page.t(navGroup(v.entitySet));
        w.res.headers["Vary"] = "HX-Request";
        if (isHtmx(w.req)) w.res.render!("list_rows.dt", page, v);
        else w.res.render!("list.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Object page
    // ------------------------------------------------------------------------------------------------------------

    /// What the user may change on an object. Mirrors the rules of the use cases, which decide in the end.
    private struct EditRights {
        bool any;           /// something can be changed
        string[] only;      /// the fields that can be changed; null = all
        bool remove;
        string notice;      /// why nothing can be changed
    }

    private EditRights rightsOf(T)(ref WebRequest w, const ref T item) {
        EditRights r;
        const actor = w.principal;
        static if (is(T == Project)) {
            immutable projectStatus = item.status;
            immutable number = item.projectDefinition;
        } else {
            Project project;
            try project = c.useCase!Project.get(w.principal, item.projectId);
            catch (NotFoundException) {}
            immutable projectStatus = project.status;
            immutable number = project.projectDefinition;
        }
        if (PsEngine.isFrozen(projectStatus)) {
            r.notice = w.page.t("detail.frozen", number, w.page.value("ProjectStatus", projectStatus.to!string));
            static if (is(T == Project))
                if (projectStatus == ProjectStatus.locked && actor.has(Scope.Approve)) {
                    r.any = true;               // unlocking
                    r.only = ["status"];
                }
            return r;
        }
        static if (isSealable!T)
            if (StatusPolicy.isTerminal(item.status)) return r;
        r.remove = actor.has(deleteScopeOf!T);
        static if (is(T == ProjectBudget)) {
            if (PsEngine.isEffective(item)) r.remove = false;
            if (item.status != BudgetStatus.planned && !actor.has(Scope.Approve)) {
                r.notice = w.page.t("detail.budgetDecided");
                return r;
            }
        }
        if (actor.has(editScopeOf!T)) {
            r.any = true;
            static if (__traits(hasMember, T, "teamFields"))
                if (!actor.has(Scope.Edit)) r.only = T.teamFields;
        } else if (isSealable!T && actor.has(Scope.Approve)) {
            r.any = true;
            r.only = ["status"];
        }
        return r;
    }

    private void newForm(T)(ref WebRequest w) @trusted {
        requireScope(w.principal, createScopeOf!T);
        const T none = T.init;
        auto values = toJson(none);
        // Links prefill a new object, e.g. "Add Activity" of a project.
        foreach (f; metadata[T.entitySet]["fields"].byValue)
            if (!flag(f, "system"))
                if (auto p = str(f, "name") in w.req.query) values[str(f, "name")] = *p;
        renderNew!T(w, values, null, null);
    }

    private void create(T)(ref WebRequest w) @trusted {
        auto meta = metadata[T.entitySet];
        auto payload = createPayload(meta, w.req.form);
        try {
            auto saved = c.useCase!T.create(w.principal, payload);
            sessions.flash(w.req, "success", w.page.t("ui.created", w.page.entityOne(T.entitySet), objectLabel(meta, toJson(saved))));
            w.res.redirect(hrefOf(T.entitySet, saved.id));
        } catch (PsException e) {
            if (!shownInForm(e)) throw e;
            const T none = T.init;
            auto values = toJson(none);
            foreach (string k, v; payload) values[k] = v;
            string[] errors = [message(w.lang, e)];
            auto fields = fieldErrors(w.lang, e, errors);
            w.res.statusCode = statusOf(e.kind);
            renderNew!T(w, values, errors, fields);
        }
    }

    private void objectPage(T)(ref WebRequest w) {
        auto item = c.useCase!T.get(w.principal, w.req.params["id"]);
        renderObject!T(w, item, toJson(item), null, null);
    }

    private void change(T)(ref WebRequest w) @trusted {
        immutable id = w.req.params["id"];
        auto meta = metadata[T.entitySet];
        auto payload = changePayload(meta, w.req.form);
        if (payload.length == 0) {
            sessions.flash(w.req, "info", w.page.t("ui.unchanged"));
            w.res.redirect(hrefOf(T.entitySet, id));
            return;
        }
        try {
            auto saved = c.useCase!T.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t("ui.saved", w.page.entityOne(T.entitySet), objectLabel(meta, toJson(saved))));
            w.res.redirect(hrefOf(T.entitySet, id));
        } catch (PsException e) {
            if (!shownInForm(e)) throw e;
            // The form again, with the values entered on top of the saved ones.
            auto item = c.useCase!T.get(w.principal, id);
            auto values = toJson(item);
            foreach (string k, v; payload) values[k] = v;
            string[] errors = [message(w.lang, e)];
            auto fields = fieldErrors(w.lang, e, errors);
            w.res.statusCode = statusOf(e.kind);
            renderObject!T(w, item, values, errors, fields);
        }
    }

    private static bool shownInForm(PsException e) {
        return e.kind == ErrorKind.validation || e.kind == ErrorKind.conflict || e.kind == ErrorKind.locked;
    }

    private void remove(T)(ref WebRequest w) {
        immutable id = w.req.params["id"];
        auto item = c.useCase!T.get(w.principal, id);
        try
            c.useCase!T.remove(w.principal, id);
        catch (PsException e) {
            if (!shownInForm(e)) throw e;
            sessions.flash(w.req, "danger", message(w.lang, e));
            w.res.redirect(hrefOf(T.entitySet, id));
            return;
        }
        sessions.flash(w.req, "success", w.page.t("ui.deleted", w.page.entityOne(T.entitySet),
            objectLabel(metadata[T.entitySet], toJson(item))));
        w.res.redirect(hrefOf(T.entitySet));
    }

    private FormView formView(T)(ref WebRequest w) {
        FormView v;
        v.entitySet = T.entitySet;
        v.label = w.page.entity(T.entitySet);
        v.icon = tablerIcon(T.icon);
        v.basePath = hrefOf(T.entitySet);
        return v;
    }

    private void renderNew(T)(ref WebRequest w, Json values, string[] errors, string[string] errorOf) {
        auto v = formView!T(w);
        v.isNew = v.editable = true;
        v.action = v.basePath ~ "/new";
        v.heading = w.page.t("detail.newTitle", w.page.entityOne(T.entitySet));
        v.errors = errors;
        v.fields = buildFields(w.page, metadata[T.entitySet], values, Json.undefined, valueHelps!T(w, values), false);
        foreach (ref f; v.fields) f.error = errorOf.get(f.name, "");
        static if (__traits(hasMember, T, "status")) limitStatus(w, v, T.init.status);
        renderForm(w, v);
    }

    private void renderObject(T)(ref WebRequest w, const ref T item, Json values, string[] errors, string[string] errorOf) {
        auto meta = metadata[T.entitySet];
        auto stored = toJson(item);
        auto rights = rightsOf!T(w, item);
        auto v = formView!T(w);
        v.id = item.id;
        v.action = hrefOf(T.entitySet, item.id);
        v.heading = objectLabel(meta, stored);
        v.canDelete = rights.remove;
        v.notice = rights.notice;
        v.errors = errors;
        v.fields = buildFields(w.page, meta, values, stored, valueHelps!T(w, values), false);
        foreach (ref f; v.fields) {
            f.error = errorOf.get(f.name, "");
            // Objects stay in their project.
            if (!rights.any || (rights.only.length && !rights.only.canFind(f.name)) || f.name == "projectId") f.readonly = true;
        }
        static if (__traits(hasMember, T, "status")) {
            v.status = w.page.value(typeof(T.status).stringof, jsonName(item.status.to!string));
            v.statusColor = statusColor(jsonName(item.status.to!string));
            limitStatus(w, v, item.status);
            static if (is(T == Project)) {
                // Unlocking returns to the status before the lock.
                if (item.status == ProjectStatus.locked)
                    foreach (ref f; v.fields)
                        if (f.name == "status") {
                            Option[] possible;
                            immutable origin = item.releasedAt.length ? "released" : "created";
                            foreach (o; f.options) if (o.value == "locked" || o.value == origin) possible ~= o;
                            f.options = possible;
                        }
            }
        }
        foreach (ref f; v.fields) {
            if (!f.readonly) v.editable = true;
            if (f.href.length) f.href = basePath ~ "/" ~ f.href;
        }
        v.systemFields = buildFields(w.page, meta, stored, stored, null, true);
        static if (is(T == Project)) {
            v.links ~= NavItem(v.action ~ "/structure", w.page.t("help.structure.title"), "sitemap");
            v.links ~= NavItem(v.action ~ "/costs", w.page.t("insight.costReport"), "report-money");
            static foreach (R; BusinessEntities)
                static if (!is(R == Project))
                    v.links ~= NavItem(hrefOf(R.entitySet) ~ "?projectId=" ~ urlEncode(item.id), w.page.entity(R.entitySet),
                        tablerIcon(R.icon));
        }
        renderForm(w, v);
    }

    private void renderForm(ref WebRequest w, FormView v) @trusted {
        auto page = w.page;
        page.title = v.heading;
        page.pretitle = v.label;
        w.res.render!("form.dt", page, v);
    }

    /// Offers only the statuses the lifecycle allows next and the user may set; without a choice the status is shown.
    private static void limitStatus(Q)(ref WebRequest w, ref FormView v, Q current) {
        alias S = Unqual!Q;     // its name is part of the i18n key
        foreach (ref f; v.fields) {
            if (f.name != "status") continue;
            Option[] possible;
            static foreach (m; EnumMembers!S)
                if (m == current || (StatusPolicy.allowed(current, m)
                        && (!StatusPolicy.needsApproval(current, m) || w.principal.has(Scope.Approve))
                        && (!StatusPolicy.needsEdit(current, m) || w.principal.has(Scope.Edit))))
                    possible ~= Option(jsonName(m.to!string), w.page.value(S.stringof, jsonName(m.to!string)));
            f.options = possible;
            if (!v.isNew && possible.length < 2) f.readonly = true;
        }
    }

    // ------------------------------------------------------------------------------------------------------------
    // Value helps
    // ------------------------------------------------------------------------------------------------------------

    /// Value helps of all reference fields; once the project is known, only its objects are offered.
    private Option[][string] valueHelps(T)(ref WebRequest w, Json values) @trusted {
        immutable projectId = is(T == Project) ? "" : str(values, "projectId");
        Option[][string] result;
        foreach (f; metadata[T.entitySet]["fields"].byValue) {
            immutable set = str(f, "ref");
            if (set.length && set !in result) result[set] = options(w.principal, set, projectId);
        }
        return result;
    }

    private Option[] options(const ref Principal actor, string entitySet, string projectId) {
        Option[] result;
        static foreach (T; BusinessEntities)
            if (entitySet == T.entitySet) {
                ListQuery q;        // top = 0: all
                static if (!is(T == Project))
                    if (projectId.length) q.filters["projectId"] = projectId;
                foreach (ref item; c.useCase!T.list(actor, q).items)
                    result ~= Option(item.id, objectLabel(metadata[T.entitySet], toJson(item)));
            }
        result.sort!((a, b) => a.label < b.label);
        return result;
    }
}
