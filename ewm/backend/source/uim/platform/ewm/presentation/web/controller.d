/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.web.controller;

import std.algorithm : map, max, min, sort;
import std.array : array, join;
import std.conv : ConvException, to;
import std.string : startsWith, strip;
import vibe.core.log : logError;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.ewm.application;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.container : Container;
import uim.platform.ewm.ports;
import uim.platform.ewm.presentation.http.pipeline : applySecurityHeaders, clientAddress;
import uim.platform.ewm.presentation.web.forms;
import uim.platform.ewm.presentation.web.models;
import uim.platform.ewm.presentation.web.session;
import uim.platform.ewm.presentation.web.texts;
import uim.platform.ewm.presentation.web.users : UserPages;

@safe:

/// Server-side rendered web UI (tabler.io + htmx, Diet templates from views/), mounted under /ui.
/// A driving adapter like the REST API: it calls the same use cases with the principal of the
/// signed-in user, whose JWT is kept in the server-side session.
///
///   GET  /ui/                     overview (KPIs, alerts, due deliveries)
///   GET  /ui/login, POST /ui/login, POST /ui/logout
///   GET  /ui/<set>                list report (htmx: rows only)
///   GET  /ui/<set>/new            create form;  POST → create
///   GET  /ui/<set>/<id>           object page;  POST → change
///   POST /ui/<set>/<id>/delete    delete
///   /ui/profile, /ui/users        own profile, user administration (see UserPages)
class WebController {
    enum basePath = "/ui";
    enum pageSize = 25;

    private Container c;
    private WebSessions sessions;
    private NavItem[] navItems;

    this(Container container) {
        this.c = container;
        this.sessions = WebSessions(container);
        static foreach (T; BusinessEntities)
            navItems ~= NavItem(basePath ~ "/" ~ T.entitySet, T.entitySet, tablerIcon(T.icon),
                navGroup(T.entitySet));
        // Group the sidebar (stable: keeps the domain's order within a group).
        import std.algorithm.mutation : SwapStrategy;
        import std.algorithm.searching : countUntil;
        static immutable groupOrder = ["launchpad.group.structure", "launchpad.group.processes", "launchpad.group.execution"];
        navItems.sort!((a, b) => groupOrder.countUntil(a.group) < groupOrder.countUntil(b.group), SwapStrategy.stable);
    }

    void registerRoutes(URLRouter router) {
        import offline_web_assets : registerOfflineWebAssets;
        registerOfflineWebAssets(router, basePath ~ "/assets");
        router.get(basePath, (HTTPServerRequest req, HTTPServerResponse res) @safe {
            res.redirect(basePath ~ "/");
        });
        router.get(basePath ~ "/login", &loginPage);
        router.post(basePath ~ "/login", &loginSubmit);
        router.post(basePath ~ "/logout", secured(&logout, true));
        router.get(basePath ~ "/", secured(&dashboard));
        new UserPages(c, this).registerRoutes(router);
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
    /// Users who have to change their password first reach only handlers with `allowPending`.
    package HTTPServerRequestDelegate secured(void delegate(ref WebRequest) @safe handler, bool allowPending = false) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            applyHeaders(res);
            WebRequest w;
            w.req = req;
            w.res = res;
            w.lang = sessions.language(req);
            w.page = anonymousPage(w.lang);
            try {
                w.principal = sessions.principal(req, res);
                if (!w.principal.authenticated) {
                    redirectToLogin(req, res);
                    return;
                }
                w.page = pageFor(w, req);
                if (req.method == HTTPMethod.POST && !sessions.checkCsrf(req))
                    throw new EwmException(ErrorKind.forbidden, "error.forbidden", ["csrf"]);
                if (w.principal.mustChangePassword && !allowPending) {
                    res.redirect(basePath ~ "/profile");
                    return;
                }
                handler(w);
            } catch (AuthenticationException e) {
                sessions.end(req, res);
                redirectToLogin(req, res);
            } catch (EwmException e) {
                renderError(w, e);
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                renderError(w, new EwmException(ErrorKind.unavailable, "error.internal"));
            }
        };
    }

    /// Page data without a signed-in user.
    private WebPage anonymousPage(string lang) {
        WebPage p;
        p.lang = lang;
        p.texts = Texts(c.messages, lang);
        return p;
    }

    private WebPage pageFor(ref WebRequest w, HTTPServerRequest req) {
        auto p = anonymousPage(w.lang);
        p.userName = w.principal.username;
        p.displayName = w.principal.displayName.length ? w.principal.displayName : w.principal.username;
        p.initials = initialsOf(p.displayName);
        p.roles = w.principal.roles.join(", ");
        p.canEdit = w.principal.has(Scope.Edit);
        p.canApprove = w.principal.has(Scope.Approve);
        p.canAdmin = w.principal.has(Scope.Admin);
        p.csrf = sessions.csrf(req);
        sessions.takeFlash(req, p.flashType, p.flashText);
        immutable path = req.requestPath.toString;
        foreach (n; navItems) {
            n.active = path == n.href || (path.length > n.href.length && path[0 .. n.href.length + 1] == n.href ~ "/");
            n.label = p.texts.entities(n.label);
            n.group = p.t(n.group);
            p.nav ~= n;
        }
        if (p.canAdmin && c.tokens.canIssue)
            p.nav ~= NavItem(basePath ~ "/users", p.t("shell.users"), "users", p.t("launchpad.group.admin"),
                path.startsWith(basePath ~ "/users"));
        p.home = path == basePath ~ "/";
        return p;
    }

    private void applyHeaders(HTTPServerResponse res) {
        applySecurityHeaders(c, res);
        res.headers["Cache-Control"] = "no-store";
        res.headers["Content-Security-Policy"] = "default-src 'self'; "
            ~ "script-src 'self'; "
            ~ "style-src 'self' 'unsafe-inline'; "
            ~ "font-src 'self' data:; "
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

    package string message(string lang, EwmException e) {
        return c.messages.text(lang, e.messageKey, e.args);
    }

    package void renderError(ref WebRequest w, EwmException e) {
        int status;
        final switch (e.kind) {
        case ErrorKind.validation: status = 400; break;
        case ErrorKind.unauthenticated: status = 401; break;
        case ErrorKind.forbidden: status = 403; break;
        case ErrorKind.notFound: status = 404; break;
        case ErrorKind.conflict: status = 409; break;
        case ErrorKind.locked: status = 423; break;
        case ErrorKind.rateLimited: status = 429; break;
        case ErrorKind.unavailable: status = 500; break;
        }
        auto page = w.page;
        auto title = page.t(status == 404 ? "notFound.title" : "msg.errorTitle");
        page.title = title;
        auto text = message(w.lang, e);
        w.res.statusCode = status;
        (() @trusted { w.res.render!("error.dt", page, status, title, text); })();
    }

    // ------------------------------------------------------------------------------------------------------------
    // Login / logout
    // ------------------------------------------------------------------------------------------------------------

    private void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        try {
            if (sessions.principal(req, res).authenticated) {
                res.redirect(safeNext(req.query.get("next", "")));
                return;
            }
        } catch (EwmException) {
            sessions.end(req, res);   // expired or revoked: show the form with a fresh session
        }
        sessions.chooseLanguage(req, res, req.query.get("lang", ""));
        renderLogin(req, res, "", req.query.get("next", ""), "");
    }

    private void loginSubmit(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        auto username = req.form.get("username", "").strip;
        auto next = req.form.get("next", "");
        if (!sessions.checkCsrf(req)) {
            renderLogin(req, res, username, next, c.messages.label(sessions.language(req), "login.sessionExpired"));
            return;
        }
        try {
            auto result = c.authentication.login(username, req.form.get("password", ""), clientAddress(c, req));
            sessions.begin(req, res, result.token.token, result.user.language);
            res.redirect(safeNext(next));
        } catch (EwmException e) {
            res.statusCode = e.kind == ErrorKind.locked ? 423 : e.kind == ErrorKind.rateLimited ? 429 : 401;
            renderLogin(req, res, username, next, message(sessions.language(req), e));
        }
    }

    private void renderLogin(HTTPServerRequest req, HTTPServerResponse res, string username, string next, string error) {
        auto page = anonymousPage(sessions.language(req));
        page.title = page.t("login.signIn");
        page.csrf = sessions.ensureCsrf(req, res);
        auto localLogin = c.tokens.canIssue;
        auto languages = supportedLanguages;
        (() @trusted { res.render!("login.dt", page, username, next, error, localLogin, languages); })();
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
        DashboardView v;
        auto page = w.page;
        auto texts = page.texts;

        foreach (t; o["tiles"].byValue) {
            TileView tile;
            auto set = t["entitySet"].get!string;
            tile.label = texts.entities(set);
            auto statusEnum = statusEnumOf(set);
            tile.icon = tablerIcon(t["icon"].get!string);
            tile.href = basePath ~ "/" ~ set;
            tile.total = t["total"].get!long;
            foreach (string status, n; t["byStatus"])
                tile.byStatus ~= StatusCount(status, texts.enumValue(statusEnum, status), n.get!long, statusColor(status));
            tile.byStatus.sort!((a, b) => a.count > b.count);
            v.tiles ~= tile;
        }

        auto a = o["alerts"];
        AlertView alert(string key, string icon, string color, string href) {
            auto n = a[key].get!long;
            return AlertView(page.t("alerts." ~ key, n.to!string), icon, n, color, basePath ~ href);
        }
        v.alerts = [
            alert("openTasks", "list-check", "blue", "/warehouse-tasks?status=open"),
            alert("overdueInbound", "truck-loading", "orange", "/inbound-deliveries"),
            alert("overdueOutbound", "truck-delivery", "red", "/outbound-deliveries"),
            alert("blockedBins", "layout-grid", "orange", "/storage-bins"),
            alert("restrictedStock", "lock", "red", "/stock-items?status=blocked"),
            alert("expiringStock", "calendar-due", "yellow", "/stock-items"),
            alert("countsToPost", "clipboard-check", "purple", "/physical-inventories?status=counted"),
            alert("resourcesUnavailable", "forklift", "secondary", "/resources"),
        ];

        auto u = o["utilization"];
        v.storageBins = u["storageBins"].get!long;
        v.occupiedBins = u["occupiedBins"].get!long;
        v.occupancy = cast(long) u["occupancy"].to!double;
        v.quants = u["quants"].get!long;
        v.stockQuantity = formatNumber(u["stockQuantity"].to!double);
        v.tasksConfirmedToday = u["tasksConfirmedToday"].get!long;

        foreach (d; o["deliveries"].byValue) {
            DeliveryView dv;
            dv.href = basePath ~ "/outbound-deliveries/" ~ d["id"].get!string;
            dv.number = d["deliveryNumber"].get!string;
            dv.customer = d["customer"].get!string;
            dv.date = d["plannedGoodsIssueDate"].get!string;
            dv.status = texts.enumValue("OutboundStatus", d["status"].get!string);
            dv.statusColor = statusColor(d["status"].get!string);
            auto r = d["readiness"];
            dv.pickedPercent = cast(long) r["pickedPercent"].to!double;
            dv.ready = r["ready"].get!bool;
            // Same placeholders as in the Fiori app: tasks, picked quantity, requested quantity, handling units.
            string[] facts = [r["openTasks"].to!string, formatNumber(r["picked"].to!double),
                formatNumber(r["requested"].to!double), r["unpackedHandlingUnits"].to!string];
            dv.blockers = r["blockers"].byValue.map!(b => c.messages.text(w.lang, b.get!string, facts)).join(" ");
            v.deliveries ~= dv;
        }
        v.generatedAt = o["generatedAt"].get!string;

        page.title = page.t("appSubtitle");
        page.pretitle = page.t("appTitle");
        w.res.render!("dashboard.dt", page, v);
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
        try q.skip = w.req.query.get("skip", "0").to!size_t;
        catch (ConvException) q.skip = 0;

        auto result = uc.list(w.principal, q);
        if (q.skip > 0 && q.skip >= result.total) {   // stale page after a filter change
            q.skip = 0;
            result = uc.list(w.principal, q);
        }

        ListView v;
        v.entitySet = T.entitySet;
        auto page = w.page;
        auto texts = page.texts;
        v.label = texts.entities(T.entitySet);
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
                v.statuses ~= Option(m.to!string, texts.enumValue(typeof(T.status).stringof, m.to!string));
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
                columns ~= ColumnView(f["name"].get!string, texts.field(T.entitySet, f["name"].get!string),
                    f["type"].get!string, r ? r.get!string : "", "enum" in f ? f["enum"].get!string : "");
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
                    cell.text = texts.enumValue(col.enumName, raw);
                    if (col.name == "status" || col.name == "priority") cell.badge = statusColor(raw);
                } else if (col.type == "boolean") {
                    cell.text = page.t(raw == "true" ? "common.yes" : "common.no");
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

        page.title = v.label;
        page.pretitle = page.t(navGroup(T.entitySet));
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
            sessions.flash(w.req, "success", w.page.t(isNew ? "msg.created" : "msg.saved",
                objectLabel(meta, toJson(saved))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet ~ "/" ~ urlEncode(saved.id));
        } catch (EwmException e) {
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
        auto texts = w.page.texts;
        v.label = texts.entities(T.entitySet);
        v.icon = tablerIcon(T.icon);
        v.basePath = basePath ~ "/" ~ T.entitySet;
        v.id = id;
        v.isNew = id.length == 0;
        v.action = v.basePath ~ "/" ~ (v.isNew ? "new" : urlEncode(id));
        v.editable = w.page.canEdit || (!v.isNew && w.page.canApprove);
        v.heading = v.isNew ? w.page.t("detail.newTitle", texts.entity(T.entitySet)) : objectLabel(meta, values);
        if (auto s = "status" in values) {
            v.status = texts.enumValue(typeof(T.status).stringof, jsonText(*s));
            v.statusColor = statusColor(jsonText(*s));
        }
        v.fields = buildFields(meta, values, refOptions, false, texts);
        foreach (ref f; v.fields) {
            f.error = fieldErrors.get(f.name, "");
            if (!v.editable) f.readonly = true;
        }
        if (!v.isNew)
            v.systemFields = buildFields(meta, values, null, true, texts);
        v.errors = errors;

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
            sessions.flash(w.req, "success", w.page.t("msg.deleted", objectLabel(meta, toJson(item))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet);
        } catch (EwmException e) {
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

    /// Name of the status enumeration of an entity set ("" without a status).
    private static string statusEnumOf(string entitySet) pure {
        static foreach (T; BusinessEntities)
            static if (__traits(hasMember, T, "status"))
                if (entitySet == T.entitySet) return typeof(T.status).stringof;
        return "";
    }

    package ref WebSessions session() return {
        return sessions;
    }
}

/// State of one web request.
struct WebRequest {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string lang = "en";
    WebPage page;
}

private import vibe.http.common : HTTPMethod;
