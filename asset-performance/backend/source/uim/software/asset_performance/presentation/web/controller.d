/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.web.controller;

import std.algorithm : canFind, map, max, min, startsWith;
import std.array : array, join;
import std.conv : ConvException, to;
import std.string : strip;
import vibe.core.log : logError;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPMethod, HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.infrastructure.configuration : AppConfig;
import uim.software.asset_performance.infrastructure.serialization : toJson;
import uim.software.asset_performance.presentation.http.controllers.entity : fieldKeys;
import uim.software.asset_performance.presentation.web.i18n;
import uim.software.asset_performance.presentation.web.models;
import uim.software.asset_performance.presentation.web.session;

@safe:

/// State of one web request inside the controller.
struct WebRequest {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    WebPage page;

    @property string lang() const { return page.lang; }
}

struct KpiTile {
    string label;
    string href;
    string icon;
    size_t count;
}

/// Server-side rendered web UI (tabler.io + htmx, Diet templates from views/), mounted under /ui.
/// A driving adapter like the REST API: it calls the same use cases with the principal of the
/// signed-in user, whose JWT is kept in the server-side session.
///
///   GET  /ui/                       overview (KPIs, risks, alerts, due maintenance)
///   GET  /ui/login, POST /ui/login, POST /ui/logout
///   GET  /ui/language?lang=de       switch language (en | de)
///   GET  /ui/help                   help (also without sign-in)
///   GET  /ui/password, POST         change own password
///   GET  /ui/<set>                  list report (htmx requests get the table only)
///   GET  /ui/<set>/<id>             object page
class WebController {
    enum pageSize = 25;

    private IAuthenticate auth;
    private IOverview overview;
    private WebSessions sessions;
    private const AppConfig config;
    private NavItem[] navItems;
    private string delegate(in Principal, string) @safe[string] nameResolvers;

    this(IAuthenticate auth, ITokenService tokens, IOverview overview, in AppConfig config) {
        this.auth = auth;
        this.overview = overview;
        this.config = config;
        this.sessions = new WebSessions(tokens, auth);
    }

    void registerRoutes(URLRouter router) {
        import offline_web_assets : registerOfflineWebAssets;
        registerOfflineWebAssets(router, uiBase ~ "/assets");
        router.get(uiBase, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect(uiBase ~ "/"); });
        router.get(uiBase ~ "/login", &loginPage);
        router.post(uiBase ~ "/login", &loginSubmit);
        router.get(uiBase ~ "/language", &switchLanguage);
        router.post(uiBase ~ "/logout", handler(&logout));
        router.get(uiBase ~ "/", handler(&dashboard));
        router.get(uiBase ~ "/help", handler(&help, false));
        router.get(uiBase ~ "/password", handler(&passwordPage));
        router.post(uiBase ~ "/password", handler(&passwordSubmit));
    }

    /// Adds list and object page of one business entity; call after registerRoutes, in menu order.
    void registerEntity(T)(URLRouter router, IManageEntity!T uc) {
        enum meta = metaOf!T();
        enum path = uiBase ~ "/" ~ T.collection;
        navItems ~= NavItem(path, "set." ~ T.collection, meta.icon, meta.group);
        nameResolvers[T.collection] = (in Principal p, string id) @safe {
            try {
                auto e = uc.get(p, id);
                return e.name.length ? e.name : id;
            } catch (Exception) {
                return id;
            }
        };
        router.get(path, handler((ref WebRequest w) @safe { list!T(w, uc, meta); }));
        router.get(path ~ "/:id", handler((ref WebRequest w) @safe { detail!T(w, uc, meta, w.req.params["id"]); }));
    }

    // ------------------------------------------------------------------------------------------------------------
    // Request pipeline
    // ------------------------------------------------------------------------------------------------------------

    /// Wraps a handler: security headers, session authentication, CSRF check on POST, error pages.
    private HTTPServerRequestDelegate handler(void delegate(ref WebRequest) @safe action, bool requireLogin = true) {
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            applyHeaders(res);
            WebRequest w;
            w.req = req;
            w.res = res;
            w.page.lang = sessions.language(req);
            try {
                try {
                    w.principal = sessions.principal(req);
                } catch (AuthenticationException e) {
                    sessions.end(req, res);
                    if (requireLogin) {
                        redirectToLogin(req, res, true);
                        return;
                    }
                }
                if (requireLogin && w.principal.isAnonymous) {
                    redirectToLogin(req, res, false);
                    return;
                }
                w.page = pageFor(w);
                if (req.method == HTTPMethod.POST && !sessions.checkCsrf(req)) {
                    renderError(w, 403, "error.csrf");
                    return;
                }
                action(w);
            } catch (NotFoundException e) {
                renderError(w, 404, "msg.notFound");
            } catch (AuthorizationException e) {
                renderError(w, 403, "msg.forbidden");
            } catch (AuthenticationException e) {
                sessions.end(req, res);
                redirectToLogin(req, res, true);
            } catch (ValidationException e) {
                renderError(w, 400, "msg.validation");
            } catch (DomainException e) {
                renderError(w, 400, "msg." ~ e.code);
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, e.msg);
                renderError(w, 500, "msg.internal");
            }
        };
    }

    private WebPage pageFor(ref WebRequest w) {
        WebPage p;
        p.lang = w.page.lang;
        p.uri = w.req.requestURI;
        p.version_ = config.serviceVersion;
        p.csrf = sessions.csrf(w.req, w.res);
        sessions.takeFlash(w.req, p.flashType, p.flashText);
        if (w.principal.isAnonymous) return p;

        p.userName = w.principal.username;
        p.displayName = w.principal.displayName.length ? w.principal.displayName : w.principal.username;
        p.initials = initialsOf(p.displayName);
        p.roles = AccessPolicy.effectiveRoles(w.principal).map!(r => translate(p.lang, "role." ~ r)).join(", ");
        p.localAccount = w.principal.authSource == "local";
        immutable path = w.req.requestPath.toString;
        foreach (n; navItems) {
            n.label = translate(p.lang, n.label);
            n.active = path == n.href || path.startsWith(n.href ~ "/");
            p.nav ~= n;
        }
        return p;
    }

    private static void applyHeaders(HTTPServerResponse res) {
        res.headers["Cache-Control"] = "no-store";
        res.headers["Referrer-Policy"] = "same-origin";
        res.headers["Content-Security-Policy"] = "default-src 'self'; "
            ~ "script-src 'self'; "
            ~ "style-src 'self' 'unsafe-inline'; "
            ~ "font-src 'self' data:; "
            ~ "img-src 'self' data:; connect-src 'self'; "
            ~ "form-action 'self'; frame-ancestors 'none'; base-uri 'self'";
    }

    private void redirectToLogin(HTTPServerRequest req, HTTPServerResponse res, bool expired) {
        string[] query;
        if (expired) query ~= "expired=1";
        if (req.method == HTTPMethod.GET && !isHtmx(req)) query ~= "next=" ~ urlEncode(req.requestURI);
        auto target = uiBase ~ "/login" ~ (query.length ? "?" ~ query.join("&") : "");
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

    private void renderError(ref WebRequest w, int status, string messageKey) {
        auto page = w.page;
        auto title = page.t("error." ~ status.to!string);
        auto text = page.t(messageKey);
        if (!page.title.length) page.title = title;
        w.res.statusCode = status;
        (() @trusted { w.res.render!("error.dt", page, status, title, text); })();
    }

    /// Only relative targets inside the UI are accepted (no open redirects).
    private static string safeNext(string next) {
        if (next.startsWith(uiBase ~ "/") && !next.startsWith("//") && !next.canFind('\\') && !next.canFind("://"))
            return next;
        return uiBase ~ "/";
    }

    // ------------------------------------------------------------------------------------------------------------
    // Sign-in / sign-out / language
    // ------------------------------------------------------------------------------------------------------------

    private void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        try {
            if (!sessions.principal(req).isAnonymous) {
                res.redirect(safeNext(req.query.get("next", "")));
                return;
            }
        } catch (Exception) {
            sessions.end(req, res);
        }
        string info;
        if (req.query.get("expired", "") == "1") info = "login.expired";
        else if (req.query.get("bye", "") == "1") info = "login.signedOut";
        renderLogin(req, res, "", req.query.get("next", ""), "", info);
    }

    private void loginSubmit(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        immutable username = req.form.get("username", "").strip;
        immutable next = req.form.get("next", "");
        if (!sessions.checkCsrf(req)) {
            renderLogin(req, res, username, next, "error.csrf", "");
            return;
        }
        if (!config.localLogin) {
            renderLogin(req, res, username, next, "msg.localLoginDisabled", "");
            return;
        }
        try {
            auto result = auth.login(LoginRequest(username, req.form.get("password", "")));
            // Keep the language the sign-in page was shown in (explicit choice or browser language).
            sessions.begin(req, res, result.token, result.expiresAt, sessions.language(req));
            res.redirect(safeNext(next));
        } catch (DomainException e) {
            res.statusCode = 401;
            renderLogin(req, res, username, next, "msg." ~ e.code, "");
        }
    }

    private void renderLogin(HTTPServerRequest req, HTTPServerResponse res, string username, string next,
            string errorKey, string infoKey) {
        WebPage page;
        page.lang = sessions.language(req);
        page.uri = req.requestURI;
        page.csrf = sessions.csrf(req, res);
        page.title = page.t("login.title");
        page.version_ = config.serviceVersion;
        auto error = errorKey.length ? page.t(errorKey) : "";
        auto info = infoKey.length ? page.t(infoKey) : "";
        immutable localLogin = config.localLogin;
        (() @trusted { res.render!("login.dt", page, username, next, error, info, localLogin); })();
    }

    private void logout(ref WebRequest w) {
        immutable lang = w.lang;
        sessions.end(w.req, w.res);
        sessions.setLanguage(w.req, w.res, lang);
        w.res.redirect(uiBase ~ "/login?bye=1");
    }

    /// Language preference is not security relevant, so a plain link (GET) is enough.
    private void switchLanguage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        sessions.setLanguage(req, res, req.query.get("lang", "en"));
        auto next = req.query.get("next", "");
        res.redirect(next.startsWith(uiBase ~ "/login") ? next : safeNext(next));
    }

    // ------------------------------------------------------------------------------------------------------------
    // Pages
    // ------------------------------------------------------------------------------------------------------------

    private void dashboard(ref WebRequest w) {
        auto o = overview.overview(w.principal);
        auto page = w.page;
        page.title = page.t("nav.overview");
        page.pretitle = page.t("dash.pretitle");
        KpiTile[] tiles;
        foreach (n; navItems) {
            immutable set = n.href[uiBase.length + 1 .. $];
            tiles ~= KpiTile(page.t(n.label), n.href, n.icon, o.counts.get(set, 0));
        }
        immutable alerts = o.indicatorsByStatus.get("critical", 0) + o.indicatorsByStatus.get("warning", 0);
        immutable highRisks = o.failureModesByRisk.get("high", 0);
        size_t equipmentTotal;
        foreach (v; o.equipmentByCriticality) equipmentTotal += v;
        (() @trusted { w.res.render!("dashboard.dt", page, o, tiles, alerts, highRisks, equipmentTotal); })();
    }

    private void help(ref WebRequest w) {
        auto page = w.page;
        page.title = page.t("help.title");
        page.pretitle = page.t("help.pretitle");
        (() @trusted { w.res.render!("help.dt", page); })();
    }

    private void passwordPage(ref WebRequest w) {
        renderPassword(w, null);
    }

    private void passwordSubmit(ref WebRequest w) {
        auto current = w.req.form.get("currentPassword", "");
        auto next = w.req.form.get("newPassword", "");
        auto confirm = w.req.form.get("confirmPassword", "");
        string[] errors;
        if (!w.page.localAccount) errors ~= w.page.t("pw.external");
        else if (next != confirm) errors ~= w.page.t("pw.mismatch");
        else if (next.length && next == current) errors ~= w.page.t("pw.same");
        if (!errors.length) {
            try {
                auth.changePassword(w.principal, current, next);
                sessions.flash(w.req, "success", w.page.t("pw.changed"));
                w.res.redirect(uiBase ~ "/");
                return;
            } catch (ValidationException e) {
                foreach (d; e.details) errors ~= w.page.t("pw." ~ d);
            } catch (DomainException e) {
                errors ~= w.page.t(e.code == "externalIdentity" ? "pw.external" : "msg." ~ e.code);
            }
        }
        w.res.statusCode = 400;
        renderPassword(w, errors);
    }

    private void renderPassword(ref WebRequest w, string[] errors) {
        auto page = w.page;
        page.title = page.t("pw.title");
        page.pretitle = page.t("pw.pretitle");
        (() @trusted { w.res.render!("password.dt", page, errors); })();
    }

    private void list(T)(ref WebRequest w, IManageEntity!T uc, in EntityMeta meta) {
        enum path = uiBase ~ "/" ~ T.collection;
        auto page = w.page;
        page.title = page.t("set." ~ T.collection);

        ListView v;
        v.basePath = path;
        v.set = T.collection;
        v.icon = meta.icon;
        v.search = w.req.query.get("search", "").strip;
        v.status = w.req.query.get("status", "").strip;
        v.sort = w.req.query.get("sort", "name").strip;
        size_t pageNo = 1;
        try pageNo = max(1, w.req.query.get("page", "1").to!size_t);
        catch (ConvException) {}

        QueryOptions o;
        o.search = v.search;
        immutable desc = v.sort.startsWith("-");
        immutable sortKey = desc ? v.sort[1 .. $] : v.sort;
        if (fieldKeys!T.canFind(sortKey)) {
            o.orderBy = sortKey;
            o.descending = desc;
        } else {
            v.sort = "name";
        }
        if (meta.statusField.length) {
            v.statuses = statusValues!T(meta.statusField);
            v.statusLabel = page.t("field." ~ meta.statusField);
            if (v.statuses.canFind(v.status)) o.filters[meta.statusField] = v.status;
            else v.status = "";
        }
        o.top = pageSize;
        o.skip = (pageNo - 1) * pageSize;
        auto result = uc.query(w.principal, o);
        if (result.items.length == 0 && result.total > 0 && pageNo > 1) {
            pageNo = (result.total + pageSize - 1) / pageSize;
            o.skip = (pageNo - 1) * pageSize;
            result = uc.query(w.principal, o);
        }

        string url(string sort, size_t pg) {
            string q = "?sort=" ~ urlEncode(sort);
            if (v.search.length) q ~= "&search=" ~ urlEncode(v.search);
            if (v.status.length) q ~= "&status=" ~ urlEncode(v.status);
            if (pg > 1) q ~= "&page=" ~ pg.to!string;
            return path ~ q;
        }

        foreach (key; meta.columns) {
            Header h;
            h.label = page.t("field." ~ key);
            h.sorted = sortKey == key ? (desc ? "desc" : "asc") : "";
            h.href = url(sortKey == key && !desc ? "-" ~ key : key, 1);
            v.headers ~= h;
        }
        foreach (ref e; result.items) {
            auto j = toJson(e);
            Row r;
            r.id = e.id;
            r.href = path ~ "/" ~ urlEncode(e.id);
            foreach (key; meta.columns) {
                Cell c;
                auto value = j[key];
                c.text = displayValue(page.lang, key, value);
                if (badgeFields.canFind(key) && c.text.length) c.badge = badgeColor(value.get!string);
                r.cells ~= c;
            }
            v.rows ~= r;
        }
        v.total = result.total;
        v.from = result.total ? o.skip + 1 : 0;
        v.to = o.skip + result.items.length;
        immutable pages = (result.total + pageSize - 1) / pageSize;
        if (pages > 1) {
            v.pages ~= PageLink("‹", url(v.sort, pageNo - 1), false, pageNo <= 1);
            foreach (i; 1 .. pages + 1) {
                if (i != 1 && i != pages && (i + 2 < pageNo || i > pageNo + 2)) {
                    if (i == 2 || i == pageNo + 3) v.pages ~= PageLink("…", "", false, true);
                    continue;
                }
                v.pages ~= PageLink(i.to!string, url(v.sort, i), i == pageNo, false);
            }
            v.pages ~= PageLink("›", url(v.sort, pageNo + 1), false, pageNo >= pages);
        }

        if (isHtmx(w.req)) (() @trusted { w.res.render!("list_rows.dt", page, v); })();
        else (() @trusted { w.res.render!("list.dt", page, v); })();
    }

    private void detail(T)(ref WebRequest w, IManageEntity!T uc, in EntityMeta meta, string id) {
        auto e = uc.get(w.principal, id);
        auto j = toJson(e);
        auto page = w.page;
        page.pretitle = page.t("one." ~ T.collection);
        page.title = e.name.length ? e.name : e.id;

        DetailView v;
        v.id = e.id;
        v.set = T.collection;
        v.icon = meta.icon;
        v.basePath = uiBase ~ "/" ~ T.collection;
        foreach (key; fieldKeys!T) {
            DetailField f;
            f.label = page.t("field." ~ key);
            auto value = j[key];
            f.text = displayValue(page.lang, key, value);
            f.multiline = multilineFields.canFind(key);
            if (badgeFields.canFind(key) && f.text.length) f.badge = badgeColor(value.get!string);
            immutable target = referenceSet(key);
            if (target.length && f.text.length) {
                f.href = uiBase ~ "/" ~ target ~ "/" ~ urlEncode(f.text);
                if (auto resolve = target in nameResolvers) f.text = (*resolve)(w.principal, f.text);
            }
            if (adminFields.canFind(key)) v.admin ~= f;
            else v.general ~= f;
        }
        (() @trusted { w.res.render!("detail.dt", page, v); })();
    }
}

/// Member names of the enumeration type of field `key` of T (for the status filter).
string[] statusValues(T)(string key) {
    import std.traits : EnumMembers, FieldNameTuple;
    import uim.software.asset_performance.application.services : fieldKey;
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        static if (is(F == enum)) {
            if (fieldKey(name) == key) {
                string[] values;
                static foreach (m; EnumMembers!F) values ~= m.to!string;
                return values;
            }
        }
    }}
    return null;
}
