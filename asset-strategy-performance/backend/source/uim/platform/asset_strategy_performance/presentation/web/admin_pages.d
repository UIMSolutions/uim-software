/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.web.admin_pages;

import std.algorithm : canFind, filter, map, sort;
import std.array : array, join;
import std.conv : to;
import std.string : indexOf, strip, toLower;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.asset_strategy_performance.application;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.container : Container;
import uim.platform.asset_strategy_performance.presentation.web.file_pages : Secure;
import uim.platform.asset_strategy_performance.presentation.web.models;
import uim.platform.asset_strategy_performance.presentation.web.session;

@safe:

/// Identity & access management of the tenant in the web UI (scope Admin, enforced by the use cases):
///   GET  /ui/admin/users              users with roles and status;  /new, /<id> → form;  POST → save
///   POST /ui/admin/users/<id>/delete
///   GET  /ui/admin/roles              authorization matrix: roles × scopes;  /new, /<id> → form;  POST → save
///   GET  /ui/admin/roles/new?from=<id>  new custom role pre-filled with the authorizations of an existing role
///   POST /ui/admin/roles/<id>/delete
///   GET  /ui/admin/audit              security audit log (sign-ins, IAM changes, file access)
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
        router.get(base ~ "/roles", secured(&roles));
        router.get(base ~ "/roles/new", secured((ref WebRequest w) @safe { roleForm(w, ""); }));
        router.post(base ~ "/roles/new", secured((ref WebRequest w) @safe { saveRole(w, ""); }));
        router.get(base ~ "/roles/:id", secured((ref WebRequest w) @safe { roleForm(w, w.req.params["id"]); }));
        router.post(base ~ "/roles/:id", secured((ref WebRequest w) @safe { saveRole(w, w.req.params["id"]); }));
        router.post(base ~ "/roles/:id/delete", secured(&deleteRole));
        router.get(base ~ "/audit", secured(&audit));
    }

    // ------------------------------------------------------------------------------------------------------------
    // Users
    // ------------------------------------------------------------------------------------------------------------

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
            fillUser(w, v, u);
        } else {
            requireScope(w.principal, Scope.Admin);
            v.roles = roleChoices(w, null);
        }
        renderUser(w, v, id);
    }

    private void fillUser(ref WebRequest w, ref UserFormView v, const ref User u) {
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
        if (isNew) payload["username"] = f.get("username", "").strip;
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
                throw new ValidationException([FieldError("confirmPassword", "validation.passwordMismatch")]);
            auto u = isNew ? c.iam.create(w.principal, payload) : c.iam.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t(isNew ? "admin.userCreated" : "admin.userSaved", u.username));
            w.res.redirect(base ~ "/users/" ~ urlEncode(u.id));
        } catch (AspException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict) throw e;
            UserFormView v;
            if (!isNew) {
                auto current = c.iam.get(w.principal, id);
                fillUser(w, v, current);
            }
            if (isNew) v.username = f.get("username", "");
            v.displayName = f.get("displayName", "");
            v.email = f.get("email", "");
            v.language = f.get("language", "");
            v.active = f.get("active", "") == "true";
            v.roles = roleChoices(w, formValues(w, "roles"));
            collectErrors(w, e, v.errors, v.fieldErrors);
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
        } catch (AspException e) {
            if (e.kind != ErrorKind.conflict) throw e;
            sessions.flash(w.req, "danger", c.messages.text(w.lang, e.messageKey, e.args));
            w.res.redirect(base ~ "/users/" ~ urlEncode(id));
        }
    }

    /// Every role of the tenant as a checkbox; PlatformOperator only for platform operators.
    private RoleChoice[] roleChoices(ref WebRequest w, const(string)[] assigned) @trusted {
        RoleChoice[] result;
        auto mayGrantPlatform = w.principal.has(Scope.TenantAdmin);
        foreach (r; c.roleManagement.list(w.principal).byValue) {
            RoleChoice ch;
            ch.name = r["name"].get!string;
            ch.label = roleLabel(w.page, ch.name);
            ch.builtIn = r["builtIn"].get!bool;
            ch.checked = assigned.canFind(ch.name);
            ch.disabled = ch.name == "PlatformOperator" && !mayGrantPlatform;
            string[] scopes;
            foreach (s; r["scopes"].byValue) scopes ~= scopeShort(w.page, s.get!string);
            ch.scopes = scopes.join(", ");
            result ~= ch;
        }
        return result;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Roles
    // ------------------------------------------------------------------------------------------------------------

    private void roles(ref WebRequest w) @trusted {
        requireScope(w.principal, Scope.Admin);
        auto page = w.page;
        RolesView v;
        static foreach (s; EnumMembers!Scope)
            if (s != Scope.TenantAdmin || w.principal.has(Scope.TenantAdmin))
                v.scopes ~= ScopeColumn(s.to!string, scopeShort(page, s.to!string),
                    page.label("scope." ~ s.to!string, s.to!string));
        foreach (r; c.roleManagement.list(w.principal).byValue) {
            RoleRowView row;
            row.name = r["name"].get!string;
            row.label = roleLabel(page, row.name);
            row.description = r["description"].get!string;
            row.builtIn = r["builtIn"].get!bool;
            row.userCount = r["userCount"].get!long;
            row.href = base ~ "/roles/" ~ urlEncode(r["id"].get!string);
            string[] granted;
            foreach (s; r["scopes"].byValue) granted ~= s.get!string;
            foreach (col; v.scopes) row.grants ~= granted.canFind(col.name);
            v.rows ~= row;
        }
        page.title = page.t("admin.roles");
        page.pretitle = page.t("group.administration");
        w.res.render!("admin_roles.dt", page, v);
    }

    private void roleForm(ref WebRequest w, string id) @trusted {
        requireScope(w.principal, Scope.Admin);
        RoleFormView v;
        if (id.length && isBuiltInRole(id)) {
            // Built-in templates are part of the authorization model: shown read only.
            v.builtIn = true;
            v.name = id;
            v.scopes = scopeChoices(w, scopesOf(id.to!Role).map!(s => s.to!string).array, true);
        } else if (id.length) {
            auto r = c.roleManagement.get(w.principal, id);
            v.name = r.name;
            v.description = r.description;
            v.modifiedAt = displayTime(r.modifiedAt);
            v.modifiedBy = r.modifiedBy;
            v.scopes = scopeChoices(w, r.scopes, false);
        } else if (w.req.query.get("from", "").strip.length) {
            auto from = w.req.query.get("from", "").strip;
            // "Copy as new role": start from the authorizations of an existing role. Scopes a tenant cannot
            // grant (TenantAdmin of PlatformOperator) are dropped; the name stays empty because it is unique.
            const(string)[] granted;
            if (isBuiltInRole(from)) {
                granted = scopesOf(from.to!Role).filter!(s => grantableByTenant(s)).map!(s => s.to!string).array;
                v.description = w.page.t("admin.copyOf", roleLabel(w.page, from));
            } else {
                auto r = c.roleManagement.get(w.principal, from);
                granted = r.scopes.filter!(s => s != "TenantAdmin").array;
                v.description = r.description.length ? r.description : w.page.t("admin.copyOf", r.name);
            }
            v.copiedFrom = roleLabel(w.page, from);
            v.scopes = scopeChoices(w, granted, false);
        } else {
            v.scopes = scopeChoices(w, ["Display"], false);
        }
        renderRole(w, v, id);
    }

    private void renderRole(ref WebRequest w, ref RoleFormView v, string id) @trusted {
        auto page = w.page;
        v.id = id;
        v.isNew = id.length == 0;
        v.action = base ~ "/roles/" ~ (v.isNew ? "new" : urlEncode(id));
        v.label = v.name.length ? roleLabel(page, v.name) : "";
        if (!v.isNew)
            foreach (ref u; c.iam.list(w.principal))
                if (u.roles.canFind(v.name)) v.holders ~= u.username;
        page.title = v.isNew ? page.t("admin.newRole") : v.label;
        page.pretitle = page.t("admin.roles");
        w.res.render!("admin_role_form.dt", page, v);
    }

    private void saveRole(ref WebRequest w, string id) {
        immutable isNew = id.length == 0;
        auto f = w.req.form;
        auto payload = Json.emptyObject;
        if (isNew) payload["name"] = f.get("name", "").strip;
        payload["description"] = f.get("description", "");
        auto selected = Json.emptyArray;
        foreach (name; formValues(w, "scopes")) selected ~= Json(name);
        payload["scopes"] = selected;
        try {
            auto r = isNew ? c.roleManagement.create(w.principal, payload) : c.roleManagement.update(w.principal, id, payload);
            sessions.flash(w.req, "success", w.page.t(isNew ? "admin.roleCreated" : "admin.roleSaved", r.name));
            w.res.redirect(base ~ "/roles/" ~ urlEncode(r.id));
        } catch (AspException e) {
            if (e.kind != ErrorKind.validation && e.kind != ErrorKind.conflict) throw e;
            RoleFormView v;
            if (!isNew) {
                auto current = c.roleManagement.get(w.principal, id);
                v.name = current.name;
                v.modifiedAt = displayTime(current.modifiedAt);
                v.modifiedBy = current.modifiedBy;
            } else {
                v.name = f.get("name", "");
            }
            v.description = f.get("description", "");
            v.scopes = scopeChoices(w, formValues(w, "scopes") ~ "Display", false);
            collectErrors(w, e, v.errors, v.fieldErrors);
            w.res.statusCode = e.kind == ErrorKind.validation ? 400 : 409;
            renderRole(w, v, id);
        }
    }

    private void deleteRole(ref WebRequest w) {
        auto id = w.req.params["id"];
        auto r = c.roleManagement.get(w.principal, id);
        try {
            c.roleManagement.remove(w.principal, id);
            sessions.flash(w.req, "success", w.page.t("admin.roleDeleted", r.name));
            w.res.redirect(base ~ "/roles");
        } catch (AspException e) {
            if (e.kind != ErrorKind.conflict) throw e;
            sessions.flash(w.req, "danger", c.messages.text(w.lang, e.messageKey, e.args));
            w.res.redirect(base ~ "/roles/" ~ urlEncode(id));
        }
    }

    private ScopeChoice[] scopeChoices(ref WebRequest w, const(string)[] granted, bool readOnly) {
        ScopeChoice[] result;
        static foreach (s; EnumMembers!Scope) {{
            immutable name = s.to!string;
            if (grantableByTenant(s) || granted.canFind(name))
                result ~= ScopeChoice(name, w.page.label("scope." ~ name, name), granted.canFind(name) || s == Scope.Display,
                    readOnly || s == Scope.Display || !grantableByTenant(s));
        }}
        return result;
    }

    // ------------------------------------------------------------------------------------------------------------
    // Audit log
    // ------------------------------------------------------------------------------------------------------------

    private void audit(ref WebRequest w) @trusted {
        auto page = w.page;
        AuditView v;
        v.search = w.req.query.get("search", "").strip;
        auto needle = v.search.toLower;
        foreach (e; c.iam.auditTrail(w.principal, 500)) {
            if (needle.length && (e.actor ~ " " ~ e.action ~ " " ~ e.target ~ " " ~ e.detail).toLower.indexOf(needle) < 0)
                continue;
            v.rows ~= AuditRowView(displayTime(e.timestamp), e.actor, e.action, e.target, e.success, e.detail);
        }
        page.title = page.t("admin.audit");
        page.pretitle = page.t("group.administration");
        w.res.render!("admin_audit.dt", page, v);
    }

    // ------------------------------------------------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------------------------------------------------

    /// All values of a repeated form field (checkbox groups).
    private static string[] formValues(ref WebRequest w, string name) @trusted {
        string[] result;
        foreach (v; w.req.form.getAll(name))
            if (v.length && !result.canFind(v)) result ~= v;
        return result;
    }

    private void collectErrors(ref WebRequest w, AspException e, ref string[] errors, ref string[string] fieldErrors) {
        foreach (fe; e.fieldErrors) {
            auto text = c.messages.text(w.lang, fe.messageKey, fe.args);
            if (fe.field.length)
                fieldErrors[fe.field] = fieldErrors.get(fe.field, "") ~ (fe.field in fieldErrors ? " " : "") ~ text;
            else
                errors ~= text;
        }
        if (!e.fieldErrors.length || e.kind != ErrorKind.validation)
            errors = c.messages.text(w.lang, e.messageKey, e.args) ~ errors;
    }

    private static string roleLabel(ref WebPage page, string name) {
        return page.label("role." ~ name, humanize(name));
    }

    /// Short scope name for matrix headers and role summaries ("Display", "Anzeigen").
    private static string scopeShort(ref WebPage page, string name) {
        return page.label("scopeShort." ~ name, name);
    }

    /// "2026-12-08T09:30:00Z" → "2026-12-08 09:30"; "" → "—".
    private static string displayTime(string iso) {
        if (!iso.length) return "—";
        return iso.length >= 16 ? iso[0 .. 10] ~ " " ~ iso[11 .. 16] : iso;
    }
}
