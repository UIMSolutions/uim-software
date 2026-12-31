/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.web.controller;

import std.algorithm : canFind, map, min, sort;
import std.array : array, join;
import std.conv : ConvException, to;
import std.string : strip;
import vibe.core.log : logError;
import vibe.data.json : Json;
import vibe.http.common : HTTPMethod;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.defense.application;
import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.container : Container;
import uim.platform.defense.ports;
import uim.platform.defense.presentation.http.pipeline : applyTransportSecurity, limitLogin;
import uim.platform.defense.presentation.web.forms;
import uim.platform.defense.presentation.web.models;
import uim.platform.defense.presentation.web.session;

@safe:

/// Server-side rendered web UI (tabler.io + htmx, Diet templates from views/),
/// mounted under /ui. A driving adapter like the REST API: it calls the same use cases with the
/// principal of the signed-in user, whose JWT is kept in the server-side session.
///
///   GET  /ui/                     overview (alerts, KPI cards per business area)
///   GET  /ui/login, POST /ui/login, POST /ui/logout
///   GET  /ui/lang/<code>?next=    switch the language (session + cookie)
///   GET  /ui/password             change password;  POST → change
///   GET  /ui/help[/<topic>]       help
///   GET  /ui/panel/alerts         alerts of the right side panel (htmx fragment)
///   GET  /ui/users                user administration (scope Admin); /new, /<id>, /<id>/unlock|sessions|delete
///   GET  /ui/<set>                list report (htmx: rows only)
///   GET  /ui/<set>/new            create form;  POST → create
///   GET  /ui/<set>/<id>           object page;  POST → change
///   POST /ui/<set>/<id>/delete    delete
///   GET  /ui/assets/ui.css|ui.js  sidebar behaviour and styles (embedded)
class WebController {
    enum basePath = "/ui";
    enum pageSize = 25;

    /// Help topics in display order: id and catalog key of the group.
    static immutable string[2][] helpTopics = [
        ["gettingStarted", "help.group.general"],
        ["signIn", "help.group.general"],
        ["overview", "help.group.general"],
        ["layout", "help.group.general"],
        ["password", "help.group.general"],
        ["listReport", "help.group.work"],
        ["objectPage", "help.group.work"],
        ["approvals", "help.group.work"],
        ["entity_missions", "help.group.areas"],
        ["entity_exercises", "help.group.areas"],
        ["entity_contingents", "help.group.areas"],
        ["entity_readiness", "help.group.areas"],
        ["entity_redeployment-orders", "help.group.areas"],
        ["entity_maintenance-tasks", "help.group.areas"],
        ["entity_budget-triggers", "help.group.areas"],
        ["entity_offline-sync-records", "help.group.areas"],
        ["iam", "help.group.reference"],
        ["roles", "help.group.reference"],
        ["api", "help.group.reference"],
    ];

    private Container c;
    private WebSessions sessions;
    private NavItem[] navItems;          /// labels are translated per request
    private string[string] statusEnums;  /// entity set → name of its status enumeration

    this(Container container) {
        this.c = container;
        this.sessions = WebSessions(container);
        static foreach (T; BusinessEntities) {
            navItems ~= NavItem(basePath ~ "/" ~ T.entitySet, T.entitySet, tablerIcon(T.icon), navGroupKey(T.entitySet));
            static if (__traits(hasMember, T, "status"))
                statusEnums[T.entitySet] = typeof(T.status).stringof;
        }
        // Group the sidebar like the launchpad (stable: keeps the domain's order within a group).
        import std.algorithm.mutation : SwapStrategy;
        navItems.sort!((a, b) => a.group == "launchpad.group.operations" && b.group != a.group, SwapStrategy.stable);
    }

    void registerRoutes(URLRouter router) {
        import offline_web_assets : registerOfflineWebAssets;
        registerOfflineWebAssets(router, basePath ~ "/assets");
        router.get(basePath, (HTTPServerRequest req, HTTPServerResponse res) @safe {
            res.redirect(basePath ~ "/");
        });
        router.get(basePath ~ "/assets/ui.css", asset!("ui.css", "text/css; charset=UTF-8"));
        router.get(basePath ~ "/assets/ui.js", asset!("ui.js", "application/javascript; charset=UTF-8"));
        router.get(basePath ~ "/login", &loginPage);
        router.post(basePath ~ "/login", &loginSubmit);
        router.get(basePath ~ "/lang/:code", &switchLanguage);
        router.post(basePath ~ "/logout", secured(&logout));
        router.get(basePath ~ "/", secured(&dashboard));
        router.get(basePath ~ "/password", secured(&passwordPage));
        router.post(basePath ~ "/password", secured(&passwordSubmit));
        router.get(basePath ~ "/help", secured((ref WebRequest w) @safe { help(w, "gettingStarted"); }));
        router.get(basePath ~ "/help/:topic", secured((ref WebRequest w) @safe { help(w, w.req.params["topic"]); }));
        router.get(basePath ~ "/panel/alerts", secured(&panelAlerts));
        router.get(basePath ~ "/users", secured(&users));
        router.get(basePath ~ "/users/new", secured((ref WebRequest w) @safe { userForm(w, ""); }));
        router.post(basePath ~ "/users/new", secured((ref WebRequest w) @safe { userSave(w, ""); }));
        router.get(basePath ~ "/users/:id", secured((ref WebRequest w) @safe { userForm(w, w.req.params["id"]); }));
        router.post(basePath ~ "/users/:id", secured((ref WebRequest w) @safe { userSave(w, w.req.params["id"]); }));
        router.post(basePath ~ "/users/:id/unlock", secured((ref WebRequest w) @safe {
            userAction(w, "iam.unlocked", (id) { c.iam.update(w.principal, id, Json(["unlock": Json(true)])); });
        }));
        router.post(basePath ~ "/users/:id/sessions", secured((ref WebRequest w) @safe {
            userAction(w, "iam.sessionsEnded", (id) { c.iam.update(w.principal, id, Json(["endSessions": Json(true)])); });
        }));
        router.post(basePath ~ "/users/:id/delete", secured((ref WebRequest w) @safe {
            userAction(w, "iam.deleted", (id) { c.iam.remove(w.principal, id); });
        }));
        static foreach (T; BusinessEntities)
            registerEntity!T(router);
        // Anything else below /ui: localized 404 page inside the shell.
        router.any(basePath ~ "/*", secured((ref WebRequest w) @safe {
            throw new NotFoundException("ui", w.req.requestPath.toString);
        }));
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
            w.lang = sessions.language(req);
            w.page = basePage(req, w.lang);
            try {
                w.principal = sessions.principal(req, res);
                if (!w.principal.authenticated) {
                    redirectToLogin(req, res);
                    return;
                }
                w.page = pageFor(w, req);
                if (req.method == HTTPMethod.POST && !sessions.checkCsrf(req))
                    throw new DefenseException(ErrorKind.forbidden, "error.csrf");
                if (w.principal.mustChangePassword && !allowedWithInitialPassword(req.requestPath.toString)) {
                    if (isHtmx(req)) res.headers["HX-Redirect"] = basePath ~ "/password", res.writeVoidBody();
                    else res.redirect(basePath ~ "/password");
                    return;
                }
                handler(w);
            } catch (AuthenticationException e) {
                sessions.end(req, res);
                redirectToLogin(req, res);
            } catch (DefenseException e) {
                renderError(w, e);
            } catch (Exception e) {
                logError("%s %s failed: %s", req.method, req.requestPath.toString, (() @trusted => e.toString)());
                renderError(w, new DefenseException(ErrorKind.unavailable, "error.internal"));
            }
        };
    }

    private static bool allowedWithInitialPassword(string path) {
        return path == basePath ~ "/password" || path == basePath ~ "/logout";
    }

    /// Page data that does not need a signed-in user (login and error pages).
    private WebPage basePage(HTTPServerRequest req, string lang) {
        WebPage p;
        p.t = Translator(c.messages, lang);
        p.lang = lang;
        foreach (ref l; supportedLanguages)
            p.languages ~= Option(l.code, l.name);
        p.currentPath = req.method == HTTPMethod.GET ? req.requestURI : req.requestPath.toString;
        p.localLogin = c.tokens.canIssue;
        p.leftCollapsed = req.cookies.get("ui.left", "") == "1";
        p.rightCollapsed = req.cookies.get("ui.right", "") == "1";
        return p;
    }

    private WebPage pageFor(ref WebRequest w, HTTPServerRequest req) {
        auto p = basePage(req, w.lang);
        p.userName = w.principal.username;
        p.displayName = w.principal.displayName.length ? w.principal.displayName : w.principal.username;
        p.initials = initialsOf(p.displayName);
        p.roles = w.principal.roles.dup;
        p.scopes = w.principal.scopes.map!(s => p.t("scope." ~ s.to!string)).join(", ");
        if (w.principal.expiresAt)
            p.sessionExpires = formatDateTime(c.clock.iso(w.principal.expiresAt));
        p.canEdit = w.principal.has(Scope.Edit);
        p.canApprove = w.principal.has(Scope.Approve);
        p.canAdmin = w.principal.has(Scope.Admin);
        p.mustChangePassword = w.principal.mustChangePassword;
        p.csrf = sessions.csrf(req);
        sessions.takeFlash(req, p.flashType, p.flashText);
        immutable path = req.requestPath.toString;
        foreach (n; navItems) {
            n.active = path == n.href || (path.length > n.href.length && path[0 .. n.href.length + 1] == n.href ~ "/");
            n.label = p.t.entityTitle(n.label);
            n.group = p.t(n.group);
            p.nav ~= n;
        }
        return p;
    }

    private void applyHeaders(HTTPServerResponse res) {
        applyTransportSecurity(c, res);
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "SAMEORIGIN";
        res.headers["Referrer-Policy"] = "same-origin";
        res.headers["Cache-Control"] = "no-store";
        res.headers["Content-Security-Policy"] = "default-src 'self'; "
            ~ "script-src 'self'; "
            ~ "style-src 'self' 'unsafe-inline'; "
            ~ "font-src 'self' data:; "
            ~ "img-src 'self' data:; connect-src 'self'; form-action 'self'; frame-ancestors 'self'";
    }

    /// Serves a file of public/ that is embedded into the binary.
    private static HTTPServerRequestDelegate asset(string file, string contentType)() {
        static immutable content = import(file);
        return (HTTPServerRequest req, HTTPServerResponse res) @safe {
            res.headers["X-Content-Type-Options"] = "nosniff";
            res.headers["Cache-Control"] = "public, max-age=300";
            res.writeBody(content, contentType);
        };
    }

    private void redirectToLogin(HTTPServerRequest req, HTTPServerResponse res) {
        auto target = basePath ~ "/login";
        if (req.method == HTTPMethod.GET && !isHtmx(req))
            target ~= "?next=" ~ urlEncode(req.requestURI);
        if (isHtmx(req)) {
            // A redirect would be swapped into the page; let htmx navigate instead.
            res.headers["HX-Redirect"] = target;
            res.writeVoidBody();
        } else {
            res.redirect(target);
        }
    }

    private static bool isHtmx(HTTPServerRequest req) {
        return req.headers.get("HX-Request", "") == "true" && req.headers.get("HX-History-Restore-Request", "") != "true";
    }

    private string message(string lang, DefenseException e) {
        return c.messages.text(lang, e.messageKey, e.args);
    }

    private void renderError(ref WebRequest w, DefenseException e) {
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
        auto title = page.t(e.kind == ErrorKind.rateLimited ? "error.page.unavailable" : "error.page." ~ e.kind.to!string);
        page.title = title;
        auto text = e.kind == ErrorKind.notFound && e.messageKey == "error.notFound" && e.args.length && e.args[0] == "ui"
            ? page.t("notFound.text") : message(w.lang, e);
        w.res.statusCode = status;
        if (isHtmx(w.req)) {
            // Fragment requests show the message in place instead of a whole page.
            (() @trusted { w.res.writeBody(`<div class="alert alert-danger m-3" role="alert">`
                ~ htmlEscape(text) ~ `</div>`, "text/html; charset=UTF-8"); })();
            return;
        }
        (() @trusted { w.res.render!("error.dt", page, status, title, text); })();
    }

    // ------------------------------------------------------------------------------------------------------------
    // Login / logout / language
    // ------------------------------------------------------------------------------------------------------------

    private void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        try {
            if (sessions.principal(req, res).authenticated) {
                res.redirect(safeNext(req.query.get("next", "")));
                return;
            }
        } catch (AuthenticationException e) {
            sessions.end(req, res);   // stale token: show the form
        }
        renderLogin(req, res, "", req.query.get("next", ""), "");
    }

    private void loginSubmit(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        auto username = req.form.get("username", "").strip;
        auto next = req.form.get("next", "");
        if (!sessions.checkCsrf(req)) {
            renderLogin(req, res, username, next, c.messages.text(sessions.language(req), "login.expired"));
            return;
        }
        try {
            limitLogin(c, req);
            auto result = c.authentication.login(username, req.form.get("password", ""));
            sessions.begin(req, res, result.token.token, result.user.language);
            res.redirect(safeNext(next));
        } catch (DefenseException e) {
            res.statusCode = e.kind == ErrorKind.locked ? 423 : e.kind == ErrorKind.rateLimited ? 429 : 401;
            renderLogin(req, res, username, next, message(sessions.language(req), e));
        }
    }

    private void renderLogin(HTTPServerRequest req, HTTPServerResponse res, string username, string next, string error) {
        auto page = basePage(req, sessions.language(req));
        page.title = page.t("login.signIn");
        page.csrf = sessions.ensureCsrf(req, res);
        page.currentPath = basePath ~ "/login" ~ (next.length ? "?next=" ~ urlEncode(next) : "");
        (() @trusted { res.render!("login.dt", page, username, next, error); })();
    }

    /// Only local paths below /ui are accepted as redirect targets (no open redirect).
    private static string safeNext(string next) {
        if (next.length > basePath.length && next[0 .. basePath.length + 1] == basePath ~ "/"
                && !next.canFind("//") && !next.canFind('\\'))
            return next;
        return basePath ~ "/";
    }

    /// GET /ui/lang/<code>?next=…: harmless without CSRF protection, it only changes the display language.
    private void switchLanguage(HTTPServerRequest req, HTTPServerResponse res) {
        applyHeaders(res);
        sessions.setLanguage(req, res, req.params["code"]);
        res.redirect(safeNext(req.query.get("next", "")));
    }

    private void logout(ref WebRequest w) {
        c.authentication.logout(w.principal);
        sessions.end(w.req, w.res);
        w.res.redirect(basePath ~ "/login");
    }

    // ------------------------------------------------------------------------------------------------------------
    // Change password
    // ------------------------------------------------------------------------------------------------------------

    private void passwordPage(ref WebRequest w) {
        renderPassword(w, PasswordView.init);
    }

    private void passwordSubmit(ref WebRequest w) {
        if (!c.tokens.canIssue) {
            w.res.redirect(basePath ~ "/password");
            return;
        }
        auto current = w.req.form.get("currentPassword", "");
        auto fresh = w.req.form.get("newPassword", "");
        auto repeat = w.req.form.get("repeatPassword", "");
        PasswordView v;
        if (!current.length)
            v.errors["currentPassword"] = c.messages.text(w.lang, "validation.required");
        if (!fresh.length)
            v.errors["newPassword"] = c.messages.text(w.lang, "validation.required");
        else if (fresh != repeat)
            v.errors["repeatPassword"] = c.messages.text(w.lang, "password.mismatch");
        if (!v.errors.length) {
            try {
                limitLogin(c, w.req);
                auto result = c.authentication.changePassword(w.principal, current, fresh);
                sessions.renew(w.req, result.token.token);
                sessions.flash(w.req, "success", c.messages.text(w.lang, "password.changed"));
                w.res.redirect(basePath ~ "/");
                return;
            } catch (ValidationException e) {
                foreach (f; e.fieldErrors) {
                    // The policy reports problems of the new password on the field "password".
                    auto field = f.field == "password" ? "newPassword" : f.field;
                    auto text = c.messages.text(w.lang, f.messageKey, f.args);
                    if (field == "currentPassword" || field == "newPassword") {
                        auto existing = field in v.errors;
                        v.errors[field] = existing ? *existing ~ " " ~ text : text;
                    } else {
                        v.messages ~= text;
                    }
                }
                if (!e.fieldErrors.length)
                    v.messages ~= message(w.lang, e);
            }
        }
        w.res.statusCode = 400;
        renderPassword(w, v);
    }

    private void renderPassword(ref WebRequest w, PasswordView v) @trusted {
        auto page = w.page;
        page.title = page.t("password.title");
        page.helpTopic = "password";
        v.rules = page.t("password.rules", c.config.auth.minPasswordLength.to!string);
        w.res.render!("password.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // User administration (the use case checks the Admin scope)
    // ------------------------------------------------------------------------------------------------------------

    private UserView userView(const ref User u, const ref Translator t) {
        UserView v;
        v.id = u.id;
        v.href = basePath ~ "/users/" ~ urlEncode(u.id);
        v.username = u.username;
        v.displayName = u.displayName.length ? u.displayName : u.username;
        v.initials = initialsOf(v.displayName);
        v.email = u.email;
        v.language = u.language;
        v.roles = u.roles.dup;
        v.active = u.active;
        v.locked = u.lockedUntil.length && u.lockedUntil > c.clock.nowIso();
        v.mustChangePassword = u.mustChangePassword;
        v.state = t(v.locked ? "iam.locked" : v.active ? "iam.active" : "iam.inactive");
        v.stateColor = v.locked ? "red" : v.active ? "green" : "orange";
        v.lastLogin = formatDateTime(u.lastLoginAt);
        return v;
    }

    /// With XSUAA the identities live in the SAP identity provider.
    private void requireLocalUsers(ref WebRequest w) {
        requireScope(w.principal, Scope.Admin);
        if (!c.tokens.canIssue)
            throw new DefenseException(ErrorKind.forbidden, "iam.xsuaaInfo");
    }

    private void users(ref WebRequest w) @trusted {
        requireLocalUsers(w);
        auto page = w.page;
        UsersView v;
        foreach (ref u; c.iam.list(w.principal))
            v.users ~= userView(u, page.t);
        page.title = page.t("iam.title");
        page.pretitle = page.t("launchpad.group.admin");
        page.helpTopic = "iam";
        w.res.render!("users.dt", page, v);
    }

    private void userForm(ref WebRequest w, string id) {
        requireLocalUsers(w);
        UserFormView v;
        if (id.length) {
            auto u = c.iam.get(w.principal, id);
            v.user = userView(u, w.page.t);
        } else {
            v.user.language = w.lang;
            v.user.roles = ["Viewer"];
        }
        renderUser(w, id, v);
    }

    private void userSave(ref WebRequest w, string id) {
        requireLocalUsers(w);
        immutable isNew = id.length == 0;
        auto form = w.req.form;
        auto roles = Json.emptyArray;
        foreach (r; form.getAll("roles")) roles ~= Json(r);
        auto payload = Json.emptyObject;
        foreach (name; ["displayName", "email", "language"])
            payload[name] = form.get(name, "").strip;
        payload["roles"] = roles;
        payload["active"] = form.get("active", "") == "true";
        payload["password"] = form.get("password", "");
        // A password reset without the check mark keeps the secure default of the use case (change required).
        immutable mustChange = form.get("mustChangePassword", "") == "true";
        if (isNew || mustChange || !form.get("password", "").length)
            payload["mustChangePassword"] = mustChange;
        if (isNew) payload["username"] = form.get("username", "").strip;
        try {
            auto saved = isNew ? c.iam.create(w.principal, payload) : c.iam.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t(isNew ? "iam.created" : "iam.saved", saved.username));
            w.res.redirect(basePath ~ "/users");
        } catch (DefenseException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict) throw e;
            // Re-show the form with the submitted values (never the password).
            UserFormView v;
            if (!isNew) {
                auto u = c.iam.get(w.principal, id);
                v.user = userView(u, w.page.t);
            } else {
                v.user.username = payload["username"].get!string;
            }
            v.user.displayName = payload["displayName"].get!string;
            v.user.email = payload["email"].get!string;
            v.user.language = payload["language"].get!string;
            v.user.roles = form.getAll("roles").dup;
            v.user.active = payload["active"].get!bool;
            v.user.mustChangePassword = mustChange;
            v.errors = [message(w.lang, e)];
            foreach (f; e.fieldErrors) {
                auto text = c.messages.text(w.lang, f.messageKey, f.args);
                auto existing = f.field in v.fieldErrors;
                v.fieldErrors[f.field] = existing ? *existing ~ " " ~ text : text;
            }
            w.res.statusCode = e.kind == ErrorKind.validation ? 400 : 409;
            renderUser(w, id, v);
        }
    }

    private void renderUser(ref WebRequest w, string id, UserFormView v) @trusted {
        import std.traits : EnumMembers;
        auto page = w.page;
        v.isNew = id.length == 0;
        v.isSelf = id == w.principal.userId;
        v.action = basePath ~ "/users/" ~ (v.isNew ? "new" : urlEncode(id));
        v.rules = page.t("password.rules", c.config.auth.minPasswordLength.to!string);
        static foreach (r; EnumMembers!Role)
            v.roles ~= Option(r.to!string, page.t("role." ~ r.to!string));
        page.title = v.isNew ? page.t("iam.createUser") : v.user.displayName;
        page.pretitle = page.t("iam.title");
        page.helpTopic = "iam";
        w.res.render!("user_form.dt", page, v);
    }

    /// Runs an action on a user and returns to the list with a message.
    private void userAction(ref WebRequest w, string messageKey, scope void delegate(string id) @safe action) {
        requireLocalUsers(w);
        auto id = w.req.params["id"];
        immutable username = c.iam.get(w.principal, id).username;
        try {
            action(id);
            sessions.flash(w.req, "success", w.page.t(messageKey, username));
        } catch (ConflictException e) {
            sessions.flash(w.req, "danger", message(w.lang, e));
        }
        w.res.redirect(basePath ~ "/users");
    }

    // ------------------------------------------------------------------------------------------------------------
    // Help
    // ------------------------------------------------------------------------------------------------------------

    private void help(ref WebRequest w, string id) @trusted {
        auto page = w.page;
        HelpView v;
        ptrdiff_t index = -1;
        foreach (i, entry; helpTopics) {
            HelpTopic topic;
            topic.id = entry[0];
            topic.title = page.t("help." ~ entry[0] ~ ".title");
            topic.group = page.t(entry[1]);
            topic.href = basePath ~ "/help/" ~ entry[0];
            topic.active = entry[0] == id;
            if (topic.active) index = i;
            v.topics ~= topic;
        }
        if (index < 0)
            throw new NotFoundException("ui", w.req.requestPath.toString);
        v.id = id;
        v.title = v.topics[index].title;
        v.body = page.t("help." ~ id ~ ".body");
        v.englishOnly = !page.t.translated("help." ~ id ~ ".body");
        if (index > 0) v.previous = v.topics[index - 1];
        if (index + 1 < v.topics.length) v.next = v.topics[index + 1];

        page.title = v.title;
        page.pretitle = page.t("help.title");
        page.helpTopic = "layout";
        w.res.render!("help.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Overview and alerts
    // ------------------------------------------------------------------------------------------------------------

    private AlertView[] alertViews(Json alerts, const ref Translator t) @trusted {
        AlertView alert(string key, string icon, string color, string href) {
            auto count = alerts[key].get!long;
            return AlertView(t("alerts." ~ key, count.to!string), icon, count, count ? color : "green", basePath ~ href);
        }
        return [
            alert("criticalReadiness", "shield-x", "red", "/readiness?status=critical"),
            alert("overdueMaintenance", "tool", "orange", "/maintenance-tasks?sort=dueAt"),
            alert("syncConflicts", "refresh-alert", "red", "/offline-sync-records?status=conflict"),
        ];
    }

    private void dashboard(ref WebRequest w) @trusted {
        auto page = w.page;
        auto t = page.t;
        auto o = c.overview.overview(w.principal);
        DashboardView v;
        v.welcome = t("launchpad.welcome", page.displayName);
        foreach (a; alertViews(o["alerts"], t))
            if (a.count) v.alerts ~= a;

        auto groups = [TileGroup(t("launchpad.group.operations")), TileGroup(t("launchpad.group.logistics"))];
        foreach (tile; o["tiles"].byValue) {
            TileView tv;
            auto set = tile["entitySet"].get!string;
            tv.label = t.entityTitle(set);
            tv.description = t.or("entity." ~ set ~ ".description", "");
            tv.icon = tablerIcon(tile["icon"].get!string);
            tv.href = basePath ~ "/" ~ set;
            tv.total = tile["total"].get!long;
            auto enumName = statusEnums.get(set, "");
            foreach (string status, n; tile["byStatus"])
                tv.byStatus ~= StatusCount(status, t.enumValue(enumName, status), n.get!long, statusColor(status));
            tv.byStatus.sort!((a, b) => a.count > b.count);
            groups[navGroupKey(set) == "launchpad.group.operations" ? 0 : 1].tiles ~= tv;
        }
        v.groups = groups;
        v.generatedAt = formatDateTime(o["generatedAt"].get!string);

        page.title = t("nav.overview");
        page.pretitle = t("appTitle");
        page.helpTopic = "overview";
        w.res.render!("dashboard.dt", page, v);
    }

    /// Alerts of the right side panel, loaded by htmx when the panel becomes visible.
    private void panelAlerts(ref WebRequest w) @trusted {
        auto page = w.page;
        auto alerts = alertViews(c.overview.overview(w.principal)["alerts"], page.t);
        w.res.render!("panel_alerts.dt", page, alerts);
    }

    // ------------------------------------------------------------------------------------------------------------
    // List report
    // ------------------------------------------------------------------------------------------------------------

    private void list(T)(ref WebRequest w, IManageEntities!T uc, Json meta) @trusted {
        enum path = basePath ~ "/" ~ T.entitySet;
        auto page = w.page;
        auto t = page.t;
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
        v.label = t.entityTitle(T.entitySet);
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
                v.statuses ~= Option(m.to!string, t.enumValue(typeof(T.status).stringof, m.to!string));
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
                ColumnView col;
                col.name = f["name"].get!string;
                col.label = t.field(col.name);
                col.type = f["type"].get!string;
                if (auto r = "ref" in f) col.refSet = r.get!string;
                if (auto e = "enum" in f) col.enumName = e.get!string;
                columns ~= col;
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
                    cell.text = t.enumValue(col.enumName, raw);
                    if (col.name == "status" || col.name == "priority" || col.name == "readinessStatus")
                        cell.badge = statusColor(raw);
                } else if (col.type == "boolean") {
                    cell.text = t(raw == "true" ? "common.yes" : "common.no");
                } else if (col.type == "datetime") {
                    cell.text = formatDateTime(raw);
                } else {
                    cell.text = raw;
                }
                row.cells ~= cell;
            }
            v.rows ~= row;
        }

        // Pager: previous, a window of pages, next.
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
        page.pretitle = t(navGroupKey(T.entitySet));
        page.helpTopic = "entity_" ~ T.entitySet;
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
            if (!w.page.canEdit)
                throw new AccessDeniedException(Scope.Edit.to!string);
            values = Json.emptyObject;
        }
        renderForm!T(w, meta, id, values, null, null);
    }

    private void save(T)(ref WebRequest w, IManageEntities!T uc, Json meta, string id) @trusted {
        immutable isNew = id.length == 0;
        auto payload = formPayload(meta, w.req.form, isNew);
        auto t = w.page.t;
        try {
            T saved = isNew ? uc.create(w.principal, payload) : uc.update(w.principal, id, payload);
            sessions.flash(w.req, "success", t(isNew ? "msg.created" : "msg.saved",
                t.entitySingular(T.entitySet) ~ " " ~ objectLabel(meta, toJson(saved))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet ~ "/" ~ urlEncode(saved.id));
        } catch (DefenseException e) {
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
            string[] errors = [message(w.lang, e)];
            foreach (f; e.fieldErrors) {
                auto text = c.messages.text(w.lang, f.messageKey, f.args);
                if (f.field.length) fieldErrors[f.field] = text;
                else errors ~= text;
            }
            w.res.statusCode = e.kind == ErrorKind.validation ? 400 : (e.kind == ErrorKind.locked ? 423 : 409);
            renderForm!T(w, meta, id, values, errors, fieldErrors);
        }
    }

    private void renderForm(T)(ref WebRequest w, Json meta, string id, Json values, string[] errors,
            string[string] fieldErrors) @trusted {
        auto page = w.page;
        auto t = page.t;
        Option[][string] refOptions;
        foreach (f; meta["fields"].byValue)
            if (auto r = "ref" in f) {
                auto set = r.get!string;
                if (!(set in refOptions)) refOptions[set] = options(w.principal, set);
            }

        FormView v;
        v.entitySet = T.entitySet;
        v.label = t.entityTitle(T.entitySet);
        v.singular = t.entitySingular(T.entitySet);
        v.icon = tablerIcon(T.icon);
        v.basePath = basePath ~ "/" ~ T.entitySet;
        v.id = id;
        v.isNew = id.length == 0;
        v.action = v.basePath ~ "/" ~ (v.isNew ? "new" : urlEncode(id));
        v.editable = page.canEdit || (!v.isNew && page.canApprove);
        v.heading = v.isNew ? t("detail.newTitle", v.singular) : objectLabel(meta, values);
        if (auto s = "status" in values) {
            v.status = t.enumValue(statusEnums.get(T.entitySet, ""), jsonText(*s));
            v.statusColor = statusColor(jsonText(*s));
        }
        v.fields = buildFields(meta, values, refOptions, false, t);
        foreach (ref f; v.fields) {
            f.error = fieldErrors.get(f.name, "");
            if (!v.editable) f.readonly = true;
        }
        if (!v.isNew)
            v.systemFields = buildFields(meta, values, null, true, t);
        v.errors = errors;

        page.title = v.heading;
        page.pretitle = v.label;
        page.helpTopic = "entity_" ~ T.entitySet;
        w.res.render!("form.dt", page, v);
    }

    private void remove(T)(ref WebRequest w, IManageEntities!T uc, string id) {
        auto meta = entityMetadata!T();
        auto item = uc.get(w.principal, id);
        auto t = w.page.t;
        try {
            uc.remove(w.principal, id);
            sessions.flash(w.req, "success", t("msg.deleted",
                t.entitySingular(T.entitySet) ~ " " ~ objectLabel(meta, toJson(item))));
            w.res.redirect(basePath ~ "/" ~ T.entitySet);
        } catch (DefenseException e) {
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

/// State of one web request.
struct WebRequest {
    HTTPServerRequest req;
    HTTPServerResponse res;
    Principal principal;
    string lang = "en";
    WebPage page;
}

private string htmlEscape(string text) pure {
    import std.array : replace;
    return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace(`"`, "&quot;");
}
