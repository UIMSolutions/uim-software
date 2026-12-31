/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.web.admin_pages;

import std.algorithm.searching : canFind;
import std.array : join;
import std.string : strip, toLower;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequestDelegate, render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.eam.application;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.container : Container;
import uim.platform.eam.presentation.web.controller : WebRequest;
import uim.platform.eam.presentation.web.models;
import uim.platform.eam.presentation.web.session;

@safe:

/// Request pipeline of the web UI (session, CSRF, error pages) around a handler.
alias Secure = HTTPServerRequestDelegate delegate(void delegate(ref WebRequest) @safe handler) @safe;

/// Identity & access management of the tenant in the web UI (scope Admin, enforced by the use cases):
///   GET  /ui/admin/users              users with roles and status;  /new, /<id> → form;  POST → save
///   POST /ui/admin/users/<id>/delete
///   GET  /ui/admin/audit?search=      security audit log
final class AdminPages {
    enum base = "/ui/admin";

    private Container c;
    private WebSessions sessions;

    this(Container container, WebSessions sessions) {
        this.c = container;
        this.sessions = sessions;
    }

    void registerRoutes(URLRouter router, Secure secured) {
        router.get(base, secured((ref WebRequest w) @safe { w.res.redirect(base ~ "/users"); }));
        router.get(base ~ "/users", secured(&users));
        router.get(base ~ "/users/new", secured((ref WebRequest w) @safe { userForm(w, ""); }));
        router.post(base ~ "/users/new", secured((ref WebRequest w) @safe { saveUser(w, ""); }));
        router.get(base ~ "/users/:id", secured((ref WebRequest w) @safe { userForm(w, w.req.params["id"]); }));
        router.post(base ~ "/users/:id", secured((ref WebRequest w) @safe { saveUser(w, w.req.params["id"]); }));
        router.post(base ~ "/users/:id/delete", secured(&deleteUser));
        router.get(base ~ "/audit", secured(&audit));
    }

    private void users(ref WebRequest w) @trusted {
        auto page = w.page;
        UserRowView[] v;
        auto now = c.clock.nowIso();
        foreach (ref u; c.iam.list(w.principal)) {
            UserRowView r;
            r.href = base ~ "/users/" ~ urlEncode(u.id);
            r.username = u.username;
            r.displayName = u.displayName;
            r.email = u.email;
            foreach (role; u.roles) r.roles ~= roleLabel(page, role);
            immutable locked = u.lockedUntil.length && u.lockedUntil > now;
            r.status = !u.active ? "inactive" : (locked ? "locked" : "active");
            r.statusColor = !u.active ? "secondary" : (locked ? "red" : "green");
            r.lastLoginAt = displayTime(u.lastLoginAt);
            v ~= r;
        }
        page.title = page.t("admin.users");
        page.pretitle = page.t("group.administration");
        w.res.render!("admin_users.dt", page, v);
    }

    private void userForm(ref WebRequest w, string id) {
        UserFormView v;
        if (id.length) {
            auto u = c.iam.get(w.principal, id);
            fill(w, v, u);
        } else {
            v.roles = roleChoices(w, ["Viewer"]);
        }
        renderUser(w, v, id);
    }

    private void fill(ref WebRequest w, ref UserFormView v, const ref User u) {
        v.username = u.username;
        v.displayName = u.displayName;
        v.email = u.email;
        v.language = u.language;
        v.active = u.active;
        v.locked = u.lockedUntil.length && u.lockedUntil > c.clock.nowIso();
        v.lockedUntil = displayTime(u.lockedUntil);
        v.lastLoginAt = displayTime(u.lastLoginAt);
        v.createdAt = displayTime(u.createdAt);
        v.createdBy = u.createdBy;
        v.self = u.id == w.principal.userId;
        v.readOnly = u.roles.canFind("PlatformAdministrator") && !w.principal.has(Scope.Platform);
        v.roles = roleChoices(w, u.roles);
    }

    private void renderUser(ref WebRequest w, ref UserFormView v, string id) @trusted {
        auto page = w.page;
        v.id = id;
        v.isNew = id.length == 0;
        v.action = base ~ "/users/" ~ (v.isNew ? "new" : urlEncode(id));
        page.title = v.isNew ? page.t("admin.newUser") : (v.displayName.length ? v.displayName : v.username);
        page.pretitle = page.t("admin.users");
        w.res.render!("admin_user_form.dt", page, v);
    }

    private void saveUser(ref WebRequest w, string id) {
        immutable isNew = id.length == 0;
        auto f = w.req.form;
        auto payload = Json.emptyObject;
        if (isNew) payload["username"] = f.get("username", "");
        payload["displayName"] = f.get("displayName", "");
        payload["email"] = f.get("email", "");
        payload["language"] = f.get("language", "");
        payload["active"] = f.get("active", "") == "true";
        auto selected = Json.emptyArray;
        foreach (name; formValues(w, "roles")) selected ~= Json(name);
        payload["roles"] = selected;
        auto password = f.get("password", "");
        if (password.length || isNew) payload["password"] = password;
        if (f.get("unlock", "") == "true") payload["unlock"] = true;
        try {
            if (password.length && password != f.get("confirmPassword", ""))
                throw new ValidationException([FieldError("confirmPassword", "ui.passwordMismatch")]);
            auto u = isNew ? c.iam.create(w.principal, payload) : c.iam.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t(isNew ? "admin.userCreated" : "admin.userSaved", u.username));
            w.res.redirect(base ~ "/users/" ~ urlEncode(u.id));
        } catch (EamException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict) throw e;
            UserFormView v;
            if (isNew) {
                v.username = f.get("username", "");
            } else {
                auto current = c.iam.get(w.principal, id);
                fill(w, v, current);
            }
            v.displayName = f.get("displayName", "");
            v.email = f.get("email", "");
            v.language = f.get("language", "");
            v.active = f.get("active", "") == "true";
            v.roles = roleChoices(w, formValues(w, "roles"));
            v.errors ~= c.messages.text(w.lang, e.messageKey, e.args);
            foreach (fe; e.fieldErrors) {
                auto text = c.messages.text(w.lang, fe.messageKey, fe.args);
                if (auto existing = fe.field in v.fieldErrors) *existing ~= " " ~ text;
                else v.fieldErrors[fe.field] = text;
            }
            w.res.statusCode = e.kind == ErrorKind.validation ? 400 : 409;
            renderUser(w, v, id);
        }
    }

    private void deleteUser(ref WebRequest w) {
        auto id = w.req.params["id"];
        auto u = c.iam.get(w.principal, id);
        try {
            c.iam.remove(w.principal, id);
            sessions.flash(w.req, "success", w.page.t("admin.userDeleted", u.username));
            w.res.redirect(base ~ "/users");
        } catch (EamException e) {
            if (e.kind != ErrorKind.conflict) throw e;
            sessions.flash(w.req, "danger", c.messages.text(w.lang, e.messageKey, e.args));
            w.res.redirect(base ~ "/users/" ~ urlEncode(id));
        }
    }

    /// Every role of the tenant as a checkbox (also the authorization check of the "new user" form).
    private RoleChoice[] roleChoices(ref WebRequest w, const(string)[] assigned) @trusted {
        RoleChoice[] result;
        foreach (r; c.iam.roleCatalog(w.principal).byValue) {
            RoleChoice ch;
            ch.name = r["name"].get!string;
            ch.label = roleLabel(w.page, ch.name);
            ch.checked = assigned.canFind(ch.name);
            ch.disabled = ch.name == "PlatformAdministrator" && !w.principal.has(Scope.Platform);
            string[] scopes;
            foreach (s; r["scopes"].byValue) scopes ~= w.page.label("scope." ~ s.get!string, s.get!string);
            ch.scopes = scopes.join(" · ");
            result ~= ch;
        }
        return result;
    }

    private void audit(ref WebRequest w) @trusted {
        auto page = w.page;
        AuditView v;
        v.search = w.req.query.get("search", "").strip;
        auto needle = v.search.toLower;
        foreach (e; c.iam.auditTrail(w.principal, 500))
            if (!needle.length || (e.actor ~ " " ~ e.action ~ " " ~ e.target ~ " " ~ e.detail).toLower.canFind(needle))
                v.rows ~= AuditRowView(displayTime(e.timestamp), e.actor, e.action, e.target, e.success, e.detail);
        page.title = page.t("admin.audit");
        page.pretitle = page.t("group.administration");
        w.res.render!("admin_audit.dt", page, v);
    }

    /// All values of a repeated form field (checkbox group).
    private static string[] formValues(ref WebRequest w, string name) @trusted {
        string[] result;
        foreach (v; w.req.form.getAll(name))
            if (v.length && !result.canFind(v)) result ~= v;
        return result;
    }

    private static string roleLabel(ref WebPage page, string name) {
        return page.label("role." ~ name, humanize(name));
    }
}
