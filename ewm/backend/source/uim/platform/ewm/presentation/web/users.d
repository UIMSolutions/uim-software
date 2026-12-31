/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.web.users;

import std.algorithm.searching : canFind;
import std.array : join;
import std.conv : to;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.ewm.application;
import uim.platform.ewm.domain;
import uim.platform.ewm.infrastructure.container : Container;
import uim.platform.ewm.presentation.web.controller : WebController, WebRequest;
import uim.platform.ewm.presentation.web.models;

@safe:

/// Own profile and user administration of the web UI:
///   GET  /ui/profile              profile and password;  POST → save
///   POST /ui/profile/password     change the own password
///   GET  /ui/users                users, roles, audit log (scope Admin)
///   GET  /ui/users/new            create form;  POST → create
///   GET  /ui/users/<id>           user;  POST → change, reset password
///   POST /ui/users/<id>/unlock | sessions | delete
class UserPages {
    private enum profilePath = WebController.basePath ~ "/profile";
    private enum usersPath = WebController.basePath ~ "/users";
    private enum auditRows = 100;

    private Container c;
    private WebController web;

    this(Container container, WebController web) {
        this.c = container;
        this.web = web;
    }

    void registerRoutes(URLRouter router) {
        if (!c.tokens.canIssue) return;   // XSUAA: identities live in the SAP identity provider
        router.get(profilePath, web.secured(&profile, true));
        router.post(profilePath, web.secured(&saveProfile, true));
        router.post(profilePath ~ "/password", web.secured(&changePassword, true));
        router.get(usersPath, web.secured(&list));
        router.get(usersPath ~ "/new", web.secured((ref WebRequest w) @safe {
            requireScope(w.principal, Scope.Admin);
            UserForm f;
            f.isNew = true;
            f.language = w.lang;
            f.mustChangePassword = true;
            f.roles = roleViews(w, [Role.Viewer.to!string]);
            renderUser(w, f);
        }));
        router.post(usersPath ~ "/new", web.secured((ref WebRequest w) @safe { save(w, ""); }));
        router.get(usersPath ~ "/:id", web.secured((ref WebRequest w) @safe {
            auto f = formOf(w, c.iam.get(w.principal, w.req.params["id"]));
            renderUser(w, f);
        }));
        router.post(usersPath ~ "/:id", web.secured((ref WebRequest w) @safe { save(w, w.req.params["id"]); }));
        router.post(usersPath ~ "/:id/unlock", web.secured((ref WebRequest w) @safe {
            change(w, "unlock", "iam.unlocked");
        }));
        router.post(usersPath ~ "/:id/sessions", web.secured((ref WebRequest w) @safe {
            change(w, "endSessions", "iam.sessionsEnded");
        }));
        router.post(usersPath ~ "/:id/delete", web.secured(&remove));
    }

    // --- Own profile --------------------------------------------------------------------------

    private void profile(ref WebRequest w) {
        auto f = formOf(w, c.authentication.profile(w.principal));
        renderProfile(w, f);
    }

    private void saveProfile(ref WebRequest w) {
        auto payload = textFields(w, "displayName", "email", "language");
        try {
            auto user = c.authentication.updateProfile(w.principal, payload);
            web.session.chooseLanguage(w.req, w.res, user.language);
            web.session.flash(w.req, "success", c.messages.label(user.language, "iam.saved", [user.username]));
            w.res.redirect(profilePath);
        } catch (EwmException e) {
            auto f = formOf(w, c.authentication.profile(w.principal));
            keepInput(w, f);
            showErrors(w, f, e);
            renderProfile(w, f);
        }
    }

    private void changePassword(ref WebRequest w) {
        auto f = formOf(w, c.authentication.profile(w.principal));
        immutable next = w.req.form.get("newPassword", "");
        if (next != w.req.form.get("repeatPassword", "")) {
            f.fieldErrors["repeatPassword"] = w.page.t("password.mismatch");
            w.res.statusCode = 400;
            renderProfile(w, f);
            return;
        }
        try {
            auto result = c.authentication.changePassword(w.principal, w.req.form.get("currentPassword", ""), next);
            web.session.begin(w.req, w.res, result.token.token, w.lang);
            web.session.flash(w.req, "success", w.page.t("password.changed"));
            w.res.redirect(WebController.basePath ~ "/");
        } catch (EwmException e) {
            showErrors(w, f, e);
            renderProfile(w, f);
        }
    }

    private void renderProfile(ref WebRequest w, UserForm v) @trusted {
        auto page = w.page;
        page.title = page.t("shell.profile");
        page.pretitle = v.username;
        immutable mustChange = w.principal.mustChangePassword;
        auto languages = supportedLanguages;
        w.res.render!("profile.dt", page, v, mustChange, languages);
    }

    // --- User administration ------------------------------------------------------------------

    private void list(ref WebRequest w) @trusted {
        immutable now = c.clock.nowIso();
        auto page = w.page;
        UserRow[] users;
        foreach (ref u; c.iam.list(w.principal)) {
            UserRow r;
            r.id = u.id;
            r.href = usersPath ~ "/" ~ urlEncode(u.id);
            r.username = u.username;
            r.displayName = u.displayName.length ? u.displayName : u.username;
            r.initials = initialsOf(r.displayName);
            r.roles = u.roles.join(", ");
            r.locked = isLocked(u, now);
            r.state = page.t(r.locked ? "iam.locked" : u.active ? "iam.active" : "iam.inactive");
            r.stateColor = r.locked ? "red" : u.active ? "green" : "secondary";
            r.lastLogin = shortTime(u.lastLoginAt);
            users ~= r;
        }
        AuditRow[] audit;
        foreach (ref e; c.iam.auditTrail(w.principal, auditRows))
            audit ~= AuditRow(shortTime(e.timestamp), e.action, e.actor, e.target, e.detail, e.success);
        auto roles = roleViews(w, null);
        page.title = page.t("iam.title");
        page.pretitle = page.t("iam.subtitle");
        w.res.render!("users.dt", page, users, roles, audit);
    }

    private void save(ref WebRequest w, string id) {
        immutable isNew = id.length == 0;
        auto payload = textFields(w, "displayName", "email", "language", "password");
        if (isNew) payload["username"] = w.req.form.get("username", "");
        auto roles = Json.emptyArray;
        foreach (r; w.req.form.getAll("roles")) roles ~= Json(r);
        payload["roles"] = roles;
        payload["active"] = w.req.form.get("active", "") == "true";
        payload["mustChangePassword"] = w.req.form.get("mustChangePassword", "") == "true";
        try {
            auto user = isNew ? c.iam.create(w.principal, payload) : c.iam.update(w.principal, id, payload);
            web.session.flash(w.req, "success", w.page.t(isNew ? "iam.created" : "iam.saved", user.username));
            w.res.redirect(usersPath);
        } catch (EwmException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict)
                throw e;
            UserForm f;
            if (isNew) {
                f.isNew = true;
                f.username = w.req.form.get("username", "");
            } else {
                f = formOf(w, c.iam.get(w.principal, id));
            }
            keepInput(w, f);
            f.active = payload["active"].get!bool;
            f.mustChangePassword = payload["mustChangePassword"].get!bool;
            f.roles = roleViews(w, w.req.form.getAll("roles"));
            showErrors(w, f, e);
            renderUser(w, f);
        }
    }

    private void change(ref WebRequest w, string flag, string message) {
        auto user = c.iam.update(w.principal, w.req.params["id"], Json([flag: Json(true)]));
        web.session.flash(w.req, "success", w.page.t(message, user.username));
        w.res.redirect(usersPath ~ "/" ~ urlEncode(user.id));
    }

    private void remove(ref WebRequest w) {
        auto user = c.iam.get(w.principal, w.req.params["id"]);
        try {
            c.iam.remove(w.principal, user.id);
            web.session.flash(w.req, "success", w.page.t("iam.deleted", user.username));
            w.res.redirect(usersPath);
        } catch (ConflictException e) {
            web.session.flash(w.req, "danger", web.message(w.lang, e));
            w.res.redirect(usersPath ~ "/" ~ urlEncode(user.id));
        }
    }

    private void renderUser(ref WebRequest w, UserForm v) @trusted {
        auto page = w.page;
        page.title = v.isNew ? page.t("iam.createUser") : v.username;
        page.pretitle = page.t("iam.title");
        auto languages = supportedLanguages;
        auto action = usersPath ~ "/" ~ (v.isNew ? "new" : urlEncode(v.id));
        w.res.render!("user.dt", page, v, action, languages);
    }

    // --- Mapping ------------------------------------------------------------------------------

    private UserForm formOf(ref WebRequest w, User user) {
        UserForm f;
        f.id = user.id;
        f.username = user.username;
        f.displayName = user.displayName;
        f.email = user.email;
        f.language = user.language;
        f.active = user.active;
        f.mustChangePassword = user.mustChangePassword;
        f.locked = isLocked(user, c.clock.nowIso());
        f.isSelf = user.id == w.principal.userId;
        f.roles = roleViews(w, user.roles);
        return f;
    }

    private RoleView[] roleViews(ref WebRequest w, const(string)[] selected) {
        RoleView[] result;
        foreach (role; [EnumMembers!Role]) {
            string[] scopes;
            foreach (s; scopesOf(role)) scopes ~= w.page.t("scope." ~ s.to!string);
            result ~= RoleView(role.to!string, w.page.t("role." ~ role.to!string), scopes.join(", "),
                selected.canFind(role.to!string));
        }
        return result;
    }

    private static Json textFields(ref WebRequest w, string[] names...) {
        auto payload = Json.emptyObject;
        foreach (name; names)
            if (name in w.req.form) payload[name] = w.req.form.get(name, "");
        return payload;
    }

    private static void keepInput(ref WebRequest w, ref UserForm f) {
        f.displayName = w.req.form.get("displayName", f.displayName);
        f.email = w.req.form.get("email", f.email);
        f.language = w.req.form.get("language", f.language);
    }

    /// Localized messages at the fields; the status code follows the kind of error.
    private void showErrors(ref WebRequest w, ref UserForm f, EwmException e) {
        f.errors = [web.message(w.lang, e)];
        foreach (ref d; e.fieldErrors) {
            auto text = c.messages.text(w.lang, d.messageKey, d.args);
            if (auto present = d.field in f.fieldErrors) *present ~= " " ~ text;
            else f.fieldErrors[d.field] = text;
        }
        w.res.statusCode = e.kind == ErrorKind.validation ? 400 : e.kind == ErrorKind.rateLimited ? 429 : 409;
    }

    /// "2026-12-03T14:27:05Z" → "2026-12-03 14:27"
    private static string shortTime(string iso) pure {
        return iso.length >= 16 ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
    }
}
