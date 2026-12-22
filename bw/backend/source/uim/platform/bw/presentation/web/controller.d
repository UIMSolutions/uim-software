/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.presentation.web.controller;

import std.algorithm : map, max, min, sort;
import std.array : array, join;
import std.conv : ConvException, to;
import std.string : strip, toLower;
import std.traits : FieldNameTuple;
import vibe.core.log : logError;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.bw.application;
import uim.platform.bw.domain;
import uim.platform.bw.infrastructure.container : Container;
import uim.platform.bw.ports;
import uim.platform.bw.presentation.http.pipeline : authenticateToken;
import uim.platform.bw.presentation.web.admin_pages : AdminPages;
import uim.platform.bw.presentation.web.file_pages : FilePages;
import uim.platform.bw.presentation.web.forms;
import uim.platform.bw.presentation.web.models;
import uim.platform.bw.presentation.web.session;

@safe:

/// Server-side rendered web UI (tabler.io + htmx, Diet templates from views/), mounted under /ui.
/// A driving adapter like the REST API: it calls the same use cases with the principal of the
/// signed-in user, whose JWT is kept in the server-side session.
///
///   GET  /ui/                     overview (needs attention, operations key figures, recent and next runs, versions, sources, queries)
///   GET  /ui/help                 help topics
///   GET  /ui/search?q=            global search over all entity sets
///   GET  /ui/notifications        notifications of the top bar (htmx fragment)
///   GET  /ui/profile              own profile;  POST → save;  POST /ui/profile/password → change password
///   GET  /ui/settings             language and theme;  POST → save
///   GET  /ui/static/<file>        stylesheet and script of the shell (embedded; not /ui/assets: entity set)
///   GET  /ui/login, POST /ui/login, POST /ui/logout
///   GET  /ui/<set>                list report (htmx: rows only)
///   GET  /ui/<set>/new            create form;  POST → create
///   GET  /ui/<set>/<id>           object page;  POST → change
///   POST /ui/<set>/<id>/delete    delete
///   /ui/files…                    file storage (FilePages)
///   /ui/admin/…                   users, roles, audit log (AdminPages)
class WebController {
    enum basePath = "/ui";
    enum pageSize = 25;

    private Container c;
    private WebSessions sessions;
    private NavItem[] navItems;
    private FilePages filePages;
    private AdminPages adminPages;

    this(Container container) {
        this.c = container;
        this.sessions = WebSessions(container);
        this.filePages = new FilePages(container, sessions);
        this.adminPages = new AdminPages(container, sessions);
        static foreach (T; BusinessEntities)
            navItems ~= NavItem(basePath ~ "/" ~ T.entitySet, humanize(T.entitySet), tablerIcon(T.icon),
                navGroup(T.entitySet));
        // Group the sidebar (stable: keeps the domain's order within a group).
        import std.algorithm.mutation : SwapStrategy;
        import std.algorithm.searching : countUntil;
        static immutable groupOrder = ["modeling", "integration", "consumption", "governance"];
        navItems.sort!((a, b) => groupOrder.countUntil(a.group) < groupOrder.countUntil(b.group), SwapStrategy.stable);
    }

    void registerRoutes(URLRouter router) {
        router.get(basePath, (HTTPServerRequest req, HTTPServerResponse res) @safe {
            res.redirect(basePath ~ "/");
        });
        router.get(basePath ~ "/login", &loginPage);
        router.post(basePath ~ "/login", &loginSubmit);
        router.post(basePath ~ "/logout", secured(&logout));
        router.get(basePath ~ "/", secured(&dashboard));
        router.get(basePath ~ "/help", secured(&help));
        router.get(basePath ~ "/search", secured(&search));
        router.get(basePath ~ "/notifications", secured(&notifications));
        router.get(basePath ~ "/profile", secured(&profile));
        router.post(basePath ~ "/profile", secured(&saveProfile));
        router.post(basePath ~ "/profile/password", secured(&changePassword));
        router.get(basePath ~ "/settings", secured(&settings));
        router.post(basePath ~ "/settings", secured(&saveSettings));
        router.get(basePath ~ "/static/:file", &asset);
        filePages.registerRoutes(router, &secured);
        adminPages.registerRoutes(router, &secured);
        static foreach (T; BusinessEntities)
            registerEntity!T(router);
    }

    private void registerEntity(T)(URLRouter router) {
        enum path = basePath ~ "/" ~ T.entitySet;
        auto meta = entityMetadata!T();
        auto uc = c.useCase!T;
        router.get(path, secured((ref WebRequest w) @safe { list!T(w, uc, meta); }));
        router.get(path ~ "/new", secured((ref WebRequest w) @safe { form!T(w, uc, meta, ""); }));
        router.post(path ~ "/new", secured((ref WebRequest w) @safe { save!T(w, uc, meta, ""); }));
        router.get(path ~ "/:id", secured((ref WebRequest w) @safe { form!T(w, uc, meta, w.req.params["id"]); }));
        router.post(path ~ "/:id", secured((ref WebRequest w) @safe { save!T(w, uc, meta, w.req.params["id"]); }));
        router.post(path ~ "/:id/delete", secured((ref WebRequest w) @safe { remove!T(w, uc, w.req.params["id"]); }));
    }

    // ------------------------------------------------------------------------------------------------------------
    // Request pipeline
    // ------------------------------------------------------------------------------------------------------------

    /// Wraps a handler: security headers, session authentication, CSRF check on POST, error pages.
    private HTTPServerRequestDelegate secured(void delegate(ref WebRequest) @safe handler) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            applyHeaders(res);
            WebRequest w;
            w.req = req;
            w.res = res;
            try {
                w.principal = sessions.principal(req, res);
                if (auto lang = "lang" in req.query)
                    sessions.setLanguage(req, *lang);
                w.lang = sessions.language(req);
                if (!w.principal.authenticated) {
                    redirectToLogin(req, res);
                    return;
                }
                w.page = pageFor(w, req);
                if (req.method == HTTPMethod.POST && !sessions.checkCsrf(req))
                    throw new BwException(ErrorKind.forbidden, "error.forbidden", ["csrf"]);
                handler(w);
            } catch (AuthenticationException e) {
                sessions.end(req, res);
                redirectToLogin(req, res);
            } catch (BwException e) {
                renderError(w, e);
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                renderError(w, new BwException(ErrorKind.unavailable, "error.internal"));
            }
        };
    }

    private WebPage pageFor(ref WebRequest w, HTTPServerRequest req) {
        WebPage p;
        p.lang = w.lang;
        p.userName = w.principal.username;
        p.displayName = w.principal.displayName.length ? w.principal.displayName : w.principal.username;
        p.initials = initialsOf(p.displayName);
        p.roles = w.principal.roles.join(", ");
        p.canEdit = isContributor(w.principal);
        p.canApprove = w.principal.has(Scope.Approve);
        p.canAdmin = w.principal.has(Scope.Admin);
        p.csrf = sessions.csrf(req);
        p.tr = translator(w.lang);
        sessions.takeFlash(req, p.flashType, p.flashText);
        p.theme = sessions.theme(req);
        p.currentUrl = withQueryParam(req.requestURI, "lang", "");
        immutable path = req.requestPath.toString;
        if (auto topics = pageKey(path) in contextHelp)
            foreach (id; *topics)
                p.helpTopics ~= helpTopic(p, id);
        foreach (n; navItems) {
            n.active = path == n.href || (path.length > n.href.length && path[0 .. n.href.length + 1] == n.href ~ "/");
            n.label = p.entity(n.href[basePath.length + 1 .. $]);
            n.group = p.label("group." ~ n.group, n.group);
            p.nav ~= n;
        }
        // Workspace and (for administrators only) identity & access management.
        void extra(string href, string labelKey, string icon, string groupKey) {
            immutable active = path == href || (path.length > href.length && path[0 .. href.length + 1] == href ~ "/");
            p.nav ~= NavItem(href, p.t(labelKey), icon, p.t(groupKey), active);
        }
        extra(basePath ~ "/files", "files.title", "files", "group.workspace");
        if (p.canAdmin) {
            extra(basePath ~ "/admin/users", "admin.users", "users", "group.administration");
            extra(basePath ~ "/admin/roles", "admin.roles", "shield-lock", "group.administration");
            extra(basePath ~ "/admin/audit", "admin.audit", "history", "group.administration");
        }
        return p;
    }

    /// Texts of the web UI in a language (ui*.properties, messages*.properties).
    private Translator translator(string lang) {
        auto messages = c.messages;
        return (string key, string fallback, const(string)[] args) @safe => messages.textOr(lang, key, fallback, args);
    }

    private static void applyHeaders(HTTPServerResponse res) {
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "SAMEORIGIN";
        res.headers["Referrer-Policy"] = "same-origin";
        res.headers["Cache-Control"] = "no-store";
        res.headers["Content-Security-Policy"] = "default-src 'self'; "
            ~ "script-src 'self' https://cdn.jsdelivr.net; "
            ~ "style-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; "
            ~ "font-src 'self' data: https://cdn.jsdelivr.net; "
            ~ "img-src 'self' data:; connect-src 'self'; form-action 'self'; frame-ancestors 'self'";
    }

    private void redirectToLogin(HTTPServerRequest req, HTTPServerResponse res) {
        auto target = basePath ~ "/login";
        if (req.method == HTTPMethod.GET && !isHtmx(req))
            target ~= "?next=" ~ urlEncode(req.requestURI);
        if (isHtmx(req)) {
            // A redirect would be swapped into the table; let htmx navigate instead.
            res.headers["HX-Redirect"] = target;
            res.writeVoidBody();
        } else {
            res.redirect(target);
        }
    }

    private static bool isHtmx(HTTPServerRequest req) {
        return req.headers.get("HX-Request", "") == "true" && req.headers.get("HX-History-Restore-Request", "") != "true";
    }

    private string message(string lang, BwException e) {
        return c.messages.text(lang, e.messageKey, e.args);
    }

    private void renderError(ref WebRequest w, BwException e) {
        int status;
        final switch (e.kind) {
        case ErrorKind.validation: status = 400; break;
        case ErrorKind.unauthenticated: status = 401; break;
        case ErrorKind.forbidden: status = 403; break;
        case ErrorKind.notFound: status = 404; break;
        case ErrorKind.conflict: status = 409; break;
        case ErrorKind.locked: status = 423; break;
        case ErrorKind.unavailable: status = 500; break;
        }
        auto page = w.page;
        if (page.tr is null) page.tr = translator(w.lang);
        auto title = page.t("ui.error." ~ e.kind.to!string);
        if (!page.title.length) page.title = title;
        auto text = message(w.lang, e);
        w.res.statusCode = status;
        (() @trusted { w.res.render!("error.dt", page, status, title, text); })();
    }

    // ------------------------------------------------------------------------------------------------------------
    // Login / logout
    // ------------------------------------------------------------------------------------------------------------

    private void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        if (auto lang = "lang" in req.query) {
            sessions.ensureCsrf(req, res);   // starts the session that keeps the choice
            sessions.setLanguage(req, *lang);
        }
        if (sessions.principal(req, res).authenticated) {
            res.redirect(safeNext(req.query.get("next", "")));
            return;
        }
        renderLogin(req, res, "", req.query.get("next", ""), "");
    }

    private void loginSubmit(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        auto username = req.form.get("username", "").strip;
        auto tenant = req.form.get("tenant", "").strip.toLower;
        auto next = req.form.get("next", "");
        if (!sessions.checkCsrf(req)) {
            renderLogin(req, res, username, next, c.messages.text(sessions.language(req), "ui.formExpired"));
            return;
        }
        try {
            auto result = c.authentication.login(tenant, username, req.form.get("password", ""));
            // The user's stored preference wins; otherwise keep a language picked on the sign-in page.
            auto picked = req.session ? req.session.get!string("lang", "") : "";
            sessions.begin(req, res, result.token.token, result.user.language.length ? result.user.language : picked);
            res.redirect(safeNext(next));
        } catch (BwException e) {
            res.statusCode = e.kind == ErrorKind.locked ? 423 : 401;
            renderLogin(req, res, username, next, message(sessions.language(req), e));
        }
    }

    private void renderLogin(HTTPServerRequest req, HTTPServerResponse res, string username, string next, string error) {
        WebPage page;
        page.lang = sessions.language(req);
        page.tr = translator(page.lang);
        page.title = page.t("ui.signIn");
        page.csrf = sessions.ensureCsrf(req, res);
        auto localLogin = c.tokens.canIssue;
        (() @trusted { res.render!("login.dt", page, username, next, error, localLogin); })();
    }

    /// Only local paths below /ui are accepted as post-login targets (no open redirect).
    private static string safeNext(string next) {
        if (next.length > basePath.length && next[0 .. basePath.length + 1] == basePath ~ "/"
                && (next.length < 2 || next[1] != '/'))
            return next;
        return basePath ~ "/";
    }

    private void logout(ref WebRequest w) {
        c.authentication.logout(w.principal);
        sessions.end(w.req, w.res);
        w.res.redirect(basePath ~ "/login");
    }

    // ------------------------------------------------------------------------------------------------------------
    // Overview
    // ------------------------------------------------------------------------------------------------------------

    private void dashboard(ref WebRequest w) @trusted {
        auto o = c.overview.overview(w.principal);
        auto page = w.page;
        DashboardView v;

        foreach (t; o["tiles"].byValue) {
            TileView tile;
            auto set = t["entitySet"].get!string;
            tile.label = page.entity(set);
            tile.icon = tablerIcon(t["icon"].get!string);
            tile.href = basePath ~ "/" ~ set;
            tile.total = t["total"].get!long;
            foreach (string status, n; t["byStatus"])
                tile.byStatus ~= StatusCount(status, page.value(status), n.get!long, statusColor(status));
            tile.byStatus.sort!((a, b) => a.count > b.count);
            v.tiles ~= tile;
        }

        v.alerts = alertsOf(page, o["attention"]);

        auto m = o["metrics"];
        long metric(string key) { return key in m ? cast(long) (m[key].to!double + 0.5) : 0; }
        v.objects = metric("objects");
        v.activeShare = metric("activeShare");
        v.chainRuns = metric("chainRunsLast24h");
        v.successRate = metric("successRate");
        v.records = metric("recordsLast24h");
        v.avgChainSeconds = "avgChainSeconds" in m ? formatNumber(m["avgChainSeconds"].to!double) : "0";
        v.queries = metric("queriesLast24h");
        v.failedRuns = metric("failedRunsLast24h");
        v.chainsScheduled = metric("chainsScheduled");
        v.sourceSystemCount = metric("sourceSystems");
        v.apisPublished = metric("apisPublished");
        v.queryEngine = c.operations.runtimeKind;

        foreach (r; o["recentRuns"].byValue) {
            RunView t;
            t.href = basePath ~ "/run-logs/" ~ urlEncode(r["id"].get!string);
            t.number = r["runNumber"].get!string;
            t.name = r["objectName"].get!string;
            auto st = r["status"].get!string;
            t.status = page.value(st);
            t.statusColor = statusColor(st);
            t.records = r["records"].get!long;
            t.duration = formatNumber(r["durationMs"].get!long / 1000.0) ~ " s";
            t.startedAt = displayTime(r["startedAt"].get!string);
            t.message = r["message"].get!string;
            v.recentRuns ~= t;
        }
        foreach (r; o["nextRuns"].byValue) {
            NextRunView t;
            t.href = basePath ~ "/process-chains/" ~ urlEncode(r["id"].get!string);
            t.name = r["technicalName"].get!string;
            t.description = r["name"].get!string;
            t.schedule = page.value(r["schedule"].get!string);
            t.nextRunAt = displayTime(r["nextRunAt"].get!string);
            auto st = r["lastRunStatus"].get!string;
            t.lastStatus = page.value(st);
            t.lastStatusColor = statusColor(st);
            v.nextRuns ~= t;
        }
        CountView[] counts(Json list, string labelKey, string delegate(string) @safe href, bool translate) {
            CountView[] result;
            long top = 1;
            foreach (x; list.byValue) top = max(top, x["count"].get!long);
            foreach (x; list.byValue) {
                auto key = x[labelKey].get!string;
                auto n = x["count"].get!long;
                result ~= CountView(translate ? page.value(key) : key, href(key), n, n * 100 / top, statusColor(key));
            }
            return result;
        }
        v.versions = counts(o["versions"], "status", (k) => basePath ~ "/search?q=" ~ urlEncode(k), true);
        v.sourceSystems = counts(o["sourceSystems"], "sourceSystem",
            (k) => basePath ~ "/data-sources?sourceSystem=" ~ urlEncode(k), false);
        v.topQueries = counts(o["topQueries"], "query", (k) => basePath ~ "/queries?technicalName=" ~ urlEncode(k), false);
        v.generatedAt = o["generatedAt"].get!string;

        page.title = page.t("ui.overview");
        page.pretitle = page.t("app.title");
        w.res.render!("dashboard.dt", page, v);
    }

    /// Attention counters of the overview (also the notifications of the top bar), from the attention catalog.
    private static AlertView[] alertsOf(ref WebPage page, Json a) @trusted {
        AlertView[] result;
        foreach (x; attentionCatalog) {
            auto n = x.key in a;
            string[] query;
            if (x.status.length) query ~= "status=" ~ x.status;
            if (x.filter.length) query ~= x.filter;
            auto href = basePath ~ "/" ~ x.entitySet ~ (query.length ? "?" ~ query.join("&") : "");
            immutable color = x.severity == "Error" ? "red" : (x.severity == "Warning" ? "orange" : "blue");
            result ~= AlertView(page.t("attention." ~ x.key), tablerIcon(x.icon), n ? n.get!long : 0, color, href);
        }
        return result;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Notifications, search
    // ------------------------------------------------------------------------------------------------------------

    /// htmx fragment of the notification dropdown (polled by the top bar); informational alerts are left out.
    private void notifications(ref WebRequest w) @trusted {
        auto page = w.page;
        NotificationsView v;
        foreach (a; alertsOf(page, c.overview.overview(w.principal)["attention"]))
            if (a.count > 0 && a.color != "blue") {
                v.items ~= a;
                v.total += a.count;
            }
        w.res.render!("notifications.dt", page, v);
    }

    /// Central search: the first hits of every entity set the user may display (GlobalSearchUseCase).
    private void search(ref WebRequest w) @trusted {
        enum maxHits = 8;
        auto page = w.page;
        SearchView v;
        v.query = w.req.query.get("q", "").strip;
        auto result = c.search.search(w.principal, v.query, maxHits);
        foreach (g; result["groups"].byValue) {
            auto set = g["entitySet"].get!string;
            SearchGroup sg;
            sg.label = page.entity(set);
            sg.icon = tablerIcon(g["icon"].get!string);
            sg.total = cast(size_t) g["total"].get!long;
            sg.moreHref = basePath ~ "/" ~ set ~ "?search=" ~ urlEncode(v.query);
            foreach (hit; g["items"].byValue) {
                SearchHit h;
                h.href = basePath ~ "/" ~ set ~ "/" ~ urlEncode(hit["id"].get!string);
                h.label = hit["title"].get!string;
                auto st = jsonText(hit["status"]);
                if (st.length) {
                    h.status = page.value(st);
                    h.statusColor = statusColor(st);
                }
                sg.hits ~= h;
            }
            v.groups ~= sg;
        }
        v.total = cast(size_t) result["total"].get!long;
        page.search = v.query;
        page.title = page.t("ui.searchResults");
        page.pretitle = page.t("app.title");
        w.res.render!("search.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Profile, settings
    // ------------------------------------------------------------------------------------------------------------

    private void profile(ref WebRequest w) {
        renderProfile(w, null, null);
    }

    private void renderProfile(ref WebRequest w, string[] errors, string[string] fieldErrors) @trusted {
        auto page = w.page;
        ProfileView v;
        v.userName = w.principal.username;
        v.displayName = page.displayName;
        foreach (r; w.principal.roles)
            v.roles ~= page.label("role." ~ r, humanize(r));
        foreach (s; w.principal.scopes)
            v.scopes ~= page.label("scope." ~ s.to!string, s.to!string);
        User user;
        v.localUser = c.authentication.tryProfile(w.principal, user);
        if (v.localUser) {
            v.email = user.email;
            v.language = user.language;
            v.lastLoginAt = displayTime(user.lastLoginAt);
            v.passwordChangedAt = displayTime(user.passwordChangedAt);
            v.createdAt = displayTime(user.createdAt);
        }
        v.errors = errors;
        v.fieldErrors = fieldErrors;
        page.title = page.t("ui.profile");
        page.pretitle = page.t("ui.account");
        w.res.render!("profile.dt", page, v);
    }

    /// Saves display name, e-mail and preferred language of the own profile (local users).
    private void saveProfile(ref WebRequest w) @trusted {
        auto f = w.req.form;
        User u;
        try {
            if (!c.authentication.updateProfile(w.principal, f.get("displayName", ""), f.get("email", ""),
                    f.get("language", ""), u))
                throw new ConflictException("error.profileExternal");
        } catch (ValidationException e) {
            string[string] fieldErrors;
            foreach (fe; e.fieldErrors)
                fieldErrors[fe.field] = c.messages.text(w.lang, fe.messageKey, fe.args);
            w.res.statusCode = 400;
            renderProfile(w, null, fieldErrors);
            return;
        }
        sessions.setLanguage(w.req, u.language);
        if (c.tokens.canIssue)
            sessions.renew(w.req, c.authentication.refresh(w.principal).token.token);
        sessions.flash(w.req, "success", c.messages.text(sessions.language(w.req), "ui.profileSaved"));
        w.res.redirect(basePath ~ "/profile");
    }

    private void changePassword(ref WebRequest w) @trusted {
        auto current = w.req.form.get("currentPassword", "");
        auto next = w.req.form.get("newPassword", "");
        if (next != w.req.form.get("confirmPassword", "")) {
            w.res.statusCode = 400;
            renderProfile(w, null, ["confirmPassword": w.page.t("ui.passwordMismatch")]);
            return;
        }
        try {
            c.authentication.changePassword(w.principal, current, next);
            sessions.flash(w.req, "success", w.page.t("ui.passwordChanged"));
            w.res.redirect(basePath ~ "/profile");
        } catch (BwException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.unauthenticated) throw e;
            string[string] fieldErrors;
            string[] errors;
            foreach (f; e.fieldErrors) {
                auto text = c.messages.text(w.lang, f.messageKey, f.args);
                // checkPassword reports on "password"; the form calls it "newPassword".
                auto field = f.field == "password" || !f.field.length ? "newPassword" : f.field;
                fieldErrors[field] = fieldErrors.get(field, "") ~ (field in fieldErrors ? " " : "") ~ text;
            }
            if (!e.fieldErrors.length) errors ~= message(w.lang, e);
            w.res.statusCode = 400;
            renderProfile(w, errors, fieldErrors);
        }
    }

    private void settings(ref WebRequest w) @trusted {
        auto page = w.page;
        SettingsView v;
        v.language = w.req.session ? w.req.session.get!string("lang", "") : "";
        v.theme = page.theme;
        page.title = page.t("ui.settings");
        page.pretitle = page.t("ui.account");
        w.res.render!("settings.dt", page, v);
    }

    /// Saves language and/or theme. The language is also stored as the user's preference (used at sign-in).
    /// Posted from the settings page and from the language items of the user menu (with `next`).
    private void saveSettings(ref WebRequest w) {
        if (auto lang = "language" in w.req.form) {
            auto language = *lang == "en" || *lang == "de" ? *lang : "";
            sessions.setLanguage(w.req, language);
            c.authentication.updatePreferences(w.principal, language);
        }
        if (auto theme = "theme" in w.req.form)
            sessions.setTheme(w.req, *theme);
        auto next = w.req.form.get("next", "");
        if (next.length) {
            w.res.redirect(safeNext(next));
            return;
        }
        sessions.flash(w.req, "success", c.messages.text(sessions.language(w.req), "ui.settingsSaved"));
        w.res.redirect(basePath ~ "/settings");
    }

    /// "2026-12-08T09:30:00Z" → "2026-12-08 09:30"; "" → "—".
    private static string displayTime(string iso) {
        if (!iso.length) return "—";
        return iso.length >= 16 ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Static assets
    // ------------------------------------------------------------------------------------------------------------

    /// Stylesheet and script of the shell, embedded at compile time (public/). CSP allows only 'self' scripts.
    private static void asset(HTTPServerRequest req, HTTPServerResponse res) {
        string body;
        string type;
        switch (req.params["file"]) {
        case "bw.css": body = import("bw.css"); type = "text/css; charset=utf-8"; break;
        case "bw.js": body = import("bw.js"); type = "application/javascript; charset=utf-8"; break;
        default:
            res.statusCode = 404;
            res.writeBody("not found", "text/plain");
            return;
        }
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["Cache-Control"] = "no-cache";   // revalidate: a new build must not be masked by a stale copy
        res.writeBody(body, type);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Help
    // ------------------------------------------------------------------------------------------------------------

    private void help(ref WebRequest w) @trusted {
        auto page = w.page;
        HelpTopic[] v;
        foreach (t; helpTopicIndex)
            v ~= helpTopic(page, t[0]);
        page.title = page.t("ui.help");
        page.pretitle = page.t("app.title");
        w.res.render!("help.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // List report
    // ------------------------------------------------------------------------------------------------------------

    private void list(T)(ref WebRequest w, IManageEntities!T uc, Json meta) @trusted {
        enum path = basePath ~ "/" ~ T.entitySet;
        ListQuery q;
        q.search = w.req.query.get("search", "").strip;
        q.status = w.req.query.get("status", "");
        q.orderBy = w.req.query.get("sort", "");
        q.descending = w.req.query.get("dir", "") == "desc";
        q.top = pageSize;
        // Field filters of deep links (overview, notifications), e.g. /ui/process-chains?lastRunStatus=failed.
        static foreach (name; FieldNameTuple!T) {{
            static if (name != "status" && name != "tenantId") {
                if (auto f = name in w.req.query)
                    if ((*f).length) q.filters[name] = *f;
            }
        }}
        try q.skip = w.req.query.get("skip", "0").to!size_t;
        catch (ConvException) q.skip = 0;

        auto result = uc.list(w.principal, q);
        if (q.skip > 0 && q.skip >= result.total) {   // stale page after a filter change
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
        static if (__traits(hasMember, T, "status")) {
            import std.traits : EnumMembers;
            static foreach (m; EnumMembers!(typeof(T.status)))
                v.statuses ~= m.to!string;
        }

        string link(string sort, bool desc, size_t skip) {
            string[] parts;
            if (q.search.length) parts ~= "search=" ~ urlEncode(q.search);
            if (q.status.length) parts ~= "status=" ~ urlEncode(q.status);
            if (sort.length) parts ~= "sort=" ~ urlEncode(sort) ~ (desc ? "&dir=desc" : "");
            if (skip) parts ~= "skip=" ~ skip.to!string;
            return path ~ (parts.length ? "?" ~ parts.join("&") : "");
        }

        ColumnView[] columns;
        foreach (f; meta["fields"].byValue)
            if (f["column"].get!bool) {
                auto r = "ref" in f;
                columns ~= ColumnView(f["name"].get!string, w.page.field(f["name"].get!string), f["type"].get!string,
                    r ? r.get!string : "");
            }
        foreach (col; columns) {
            immutable sorted = q.orderBy == col.name;
            v.headers ~= SortLink(col.label, link(col.name, sorted && !q.descending, 0),
                sorted ? (q.descending ? "desc" : "asc") : "");
        }

        string[string][string] refLabels;
        foreach (col; columns)
            if (col.refSet.length && !(col.refSet in refLabels)) {
                string[string] labels;
                foreach (o; options(w.principal, col.refSet)) labels[o.value] = o.label;
                refLabels[col.refSet] = labels;
            }

        foreach (ref item; result.items) {
            auto j = toJson(item);
            RowView row;
            row.id = item.id;
            row.href = path ~ "/" ~ urlEncode(item.id);
            foreach (col; columns) {
                CellView cell;
                auto raw = jsonText(j[col.name]);
                if (col.refSet.length) {
                    cell.text = refLabels[col.refSet].get(raw, raw);
                    if (raw.length) cell.href = basePath ~ "/" ~ col.refSet ~ "/" ~ urlEncode(raw);
                } else if (col.type == "enum") {
                    cell.text = w.page.value(raw);
                    if (col.name == "status" || col.name == "priority" || col.name == "severity")
                        cell.badge = statusColor(raw);
                } else if (col.type == "datetime" && raw.length >= 16) {
                    cell.text = raw[0 .. 10] ~ " " ~ raw[11 .. 16];
                } else {
                    cell.text = raw;
                }
                row.cells ~= cell;
            }
            v.rows ~= row;
        }

        // Pager: first, previous, a window of pages, next, last.
        immutable pages = (result.total + pageSize - 1) / pageSize;
        immutable current = q.skip / pageSize;
        if (pages > 1) {
            v.pages ~= PageLink("‹", link(q.orderBy, q.descending, current > 0 ? (current - 1) * pageSize : 0), false, current == 0);
            immutable first = current > 2 ? current - 2 : 0;
            immutable last = min(pages, first + 5);
            foreach (p; first .. last)
                v.pages ~= PageLink((p + 1).to!string, link(q.orderBy, q.descending, p * pageSize), p == current, false);
            v.pages ~= PageLink("›", link(q.orderBy, q.descending, (current + 1) * pageSize), false, current + 1 >= pages);
        }

        auto page = w.page;
        page.title = v.label;
        page.pretitle = page.label("group." ~ navGroup(T.entitySet), navGroup(T.entitySet));
        if (isHtmx(w.req))
            w.res.render!("list_rows.dt", page, v);
        else
            w.res.render!("list.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Object page
    // ------------------------------------------------------------------------------------------------------------

    private void form(T)(ref WebRequest w, IManageEntities!T uc, Json meta, string id) {
        Json values;
        if (id.length) {
            auto item = uc.get(w.principal, id);
            values = toJson(item);
        } else {
            values = Json.emptyObject;
        }
        renderForm!T(w, meta, id, values, null, null);
    }

    private void save(T)(ref WebRequest w, IManageEntities!T uc, Json meta, string id) @trusted {
        immutable isNew = id.length == 0;
        auto payload = formPayload(meta, w.req.form, isNew);
        try {
            T saved = isNew ? uc.create(w.principal, payload) : uc.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t(isNew ? "ui.created" : "ui.saved", w.page.entityOne(T.entitySet),
                objectLabel(meta, toJson(saved))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet ~ "/" ~ urlEncode(saved.id));
        } catch (BwException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict && e.kind != ErrorKind.locked)
                throw e;
            // Re-show the form with the submitted values and the localized messages.
            Json values = Json.emptyObject;
            if (!isNew) {
                auto current = uc.get(w.principal, id);
                values = toJson(current);
            }
            foreach (string k, v; payload) values[k] = v;
            string[string] fieldErrors;
            foreach (f; e.fieldErrors) {
                auto text = c.messages.text(w.lang, f.messageKey, f.args);
                if (f.field.length) fieldErrors[f.field] = text;
            }
            string[] errors = [message(w.lang, e)];
            foreach (f; e.fieldErrors)
                if (!f.field.length) errors ~= c.messages.text(w.lang, f.messageKey, f.args);
            w.res.statusCode = e.kind == ErrorKind.validation ? 400 : (e.kind == ErrorKind.locked ? 423 : 409);
            renderForm!T(w, meta, id, values, errors, fieldErrors);
        }
    }

    private void renderForm(T)(ref WebRequest w, Json meta, string id, Json values, string[] errors,
            string[string] fieldErrors) @trusted {
        Option[][string] refOptions;
        foreach (f; meta["fields"].byValue)
            if (auto r = "ref" in f) {
                auto set = r.get!string;
                if (!(set in refOptions)) refOptions[set] = options(w.principal, set);
            }

        FormView v;
        v.entitySet = T.entitySet;
        v.label = w.page.entity(T.entitySet);
        v.icon = tablerIcon(T.icon);
        v.basePath = basePath ~ "/" ~ T.entitySet;
        v.id = id;
        v.isNew = id.length == 0;
        v.action = v.basePath ~ "/" ~ (v.isNew ? "new" : urlEncode(id));
        v.editable = w.page.canEdit || (!v.isNew && w.page.canApprove);
        v.heading = v.isNew ? w.page.t("ui.newObject", w.page.entityOne(T.entitySet)) : objectLabel(meta, values);
        if (auto s = "status" in values) {
            v.status = w.page.value(jsonText(*s));
            v.statusColor = statusColor(jsonText(*s));
        }
        v.fields = buildFields(meta, values, refOptions, false);
        foreach (ref f; v.fields) {
            f.label = w.page.field(f.name);
            f.error = fieldErrors.get(f.name, "");
            if (!v.editable) f.readonly = true;
        }
        if (!v.isNew)
            v.systemFields = buildFields(meta, values, null, true);
        foreach (ref f; v.systemFields)
            f.label = w.page.field(f.name);
        v.errors = errors;
        if (!v.isNew) {
            v.attachments = filePages.rows(w, c.files.list(w.principal, T.entitySet, id), false);
            v.canUpload = w.page.canEdit;
            v.maxFileBytes = c.files.usage(w.principal).maxFileBytes;
            v.maxFile = formatBytes(v.maxFileBytes);
        }

        auto page = w.page;
        page.title = v.heading;
        page.pretitle = v.label;
        w.res.render!("form.dt", page, v);
    }

    private void remove(T)(ref WebRequest w, IManageEntities!T uc, string id) {
        auto meta = entityMetadata!T();
        auto item = uc.get(w.principal, id);
        try {
            uc.remove(w.principal, id);
            sessions.flash(w.req, "success", w.page.t("ui.deleted", w.page.entityOne(T.entitySet),
                objectLabel(meta, toJson(item))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet);
        } catch (BwException e) {
            if (e.kind != ErrorKind.conflict && e.kind != ErrorKind.locked && e.kind != ErrorKind.validation)
                throw e;
            sessions.flash(w.req, "danger", message(w.lang, e));
            w.res.redirect(basePath ~ "/" ~ T.entitySet ~ "/" ~ urlEncode(id));
        }
    }

    // ------------------------------------------------------------------------------------------------------------
    // Value helps
    // ------------------------------------------------------------------------------------------------------------

    /// Options of a value help: all objects of the referenced entity set the user may see.
    private Option[] options(const ref Principal actor, string entitySet) {
        static foreach (T; BusinessEntities)
            if (entitySet == T.entitySet) {
                ListQuery q;
                q.top = 0;   // all
                q.orderBy = "id";
                auto meta = entityMetadata!T();
                Option[] result;
                foreach (ref item; c.useCase!T.list(actor, q).items)
                    result ~= Option(item.id, objectLabel(meta, toJson(item)));
                result.sort!((a, b) => a.label < b.label);
                return result;
            }
        return null;
    }
}

private import vibe.http.common : HTTPMethod;
