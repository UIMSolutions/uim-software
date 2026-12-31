module uim.platform.cve.presentation.web.admin_pages;

import std.conv : to;
import vibe.http.router : URLRouter;
import vibe.http.server : render;
import uim.platform.cve.application.dtos;
import uim.platform.cve.domain;
import uim.platform.cve.ports.usecases : UseCases;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.web.account_pages : languageOptions;
import uim.platform.cve.presentation.web.form_mapper;
import uim.platform.cve.presentation.web.models;
import uim.platform.cve.presentation.web.pipeline;
import uim.platform.cve.presentation.web.record_pages : sendDetails;
import uim.platform.cve.presentation.web.rendering;

@safe:

/// Users, roles with their rights, and the audit log.
class AdminPages {
    private Services s;
    private UseCases c;

    this(Services s, URLRouter router, WebPipeline p) {
        this.s = s;
        c = s.cases;
        router.get("/users", p.handle(WebAccess.full, &users));
        router.get("/users/new", p.handle(WebAccess.full, &newUser));
        router.post("/users", p.handle(WebAccess.full, &createUser));
        router.get("/users/:id", p.handle(WebAccess.full, &user));
        router.get("/users/:id/details", p.handle(WebAccess.full, &userDetails));
        router.put("/users/:id", p.handle(WebAccess.full, &updateUser));
        router.delete_("/users/:id", p.handle(WebAccess.full, &removeUser));
        router.post("/users/:id/password", p.handle(WebAccess.full, &resetPassword));

        router.get("/roles", p.handle(WebAccess.full, &roles));
        router.get("/roles/new", p.handle(WebAccess.full, &newRole));
        router.post("/roles", p.handle(WebAccess.full, &createRole));
        router.get("/roles/:id", p.handle(WebAccess.full, &role));
        router.get("/roles/:id/details", p.handle(WebAccess.full, &roleDetails));
        router.put("/roles/:id", p.handle(WebAccess.full, &updateRole));
        router.delete_("/roles/:id", p.handle(WebAccess.full, &removeRole));

        router.get("/audit", p.handle(WebAccess.full, &audit));
    }

    // --- Users ---------------------------------------------------------------------------------

    private void users(ref WebContext ctx) {
        auto page = ctx.page;
        ListView v;
        v.path = "/users";
        v.headers = [page.t("username"), page.t("email"), page.t("role"), page.t("status"), page.t("lastLogin")];
        v.createHref = "/users/new";
        sendList(ctx, page.t("navUsers"), v, c.users.list(ctx.principal, ctx.query("search")), (User u) => Row(
            "/users/" ~ u.id, "/users/" ~ u.id ~ "/details", u.username,
            [Cell(u.username, "", u.displayName), Cell(u.email), Cell(page.role(u.role)), state(page, u),
                Cell(timeText(u.lastLoginAt))]));
    }

    private Cell state(const Page page, const User u) {
        return u.lockedUntil > s.clock.now ? Cell(page.t("locked"), "red")
            : u.active ? Cell(page.t("active"), "green") : Cell(page.t("inactive"), "secondary");
    }

    private FormView userForm(ref WebContext ctx, const User u) {
        const page = ctx.page;
        FormView v;
        v.isNew = !u.id.length;
        v.path = "/users" ~ (v.isNew ? "" : "/" ~ u.id);
        v.back = "/users";
        v.version_ = u.version_;
        // Only roles that the caller may assign. The current one is always shown.
        Option[] options;
        foreach (r; c.roles.list(ctx.principal)) {
            immutable allowed = covers(ctx.principal.scopes, r.role.rights);
            if (allowed || r.role.name == u.role) options ~= Option(r.role.name, page.role(r.role.name));
            if (!allowed && r.role.name == u.role) v.editable = false;
        }
        v.fields = [
            Field("username", page.t("username"), "text", v.isNew, "", null, "", "", !v.isNew),
            Field("displayName", page.t("displayName"), "text", true),
            Field("email", page.t("email"), "email"),
            Field("role", page.t("role"), "select", true, "", options),
            Field("language", page.t("language"), "select", false, "", languageOptions(page))
        ];
        if (!v.isNew) v.fields ~= Field("active", page.t("active"), "check");
        showRecord(v.fields, u);
        if (!v.isNew && v.editable) {
            v.reset = Action(v.path ~ "/password", "key", page.t("resetPassword"), page.t("confirmReset", u.username));
            v.remove = Action(v.path, "trash", page.t("delete"), page.t("confirmDelete", u.username));
        }
        return v;
    }

    private void newUser(ref WebContext ctx) {
        if (!ctx.principal.has(Scope.Users)) throw forbidden();
        User u;
        u.role = "Viewer";
        sendForm(ctx, ctx.page.t("create") ~ ": " ~ ctx.page.t("username"), userForm(ctx, u));
    }

    private void user(ref WebContext ctx) {
        auto u = c.users.get(ctx.principal, ctx.id);
        ctx.page.details = "/users/" ~ u.id ~ "/details";
        sendForm(ctx, u.username, userForm(ctx, u));
    }

    private void createUser(ref WebContext ctx) {
        User u;
        if (!ctx.principal.has(Scope.Users)) throw forbidden();
        auto view = userForm(ctx, u);
        submitForm(ctx, view, {
            readInto(ctx.req.form, view.fields, u);
            showPassword(ctx, c.users.create(ctx.principal, u));
        });
    }

    private void updateUser(ref WebContext ctx) {
        auto view = userForm(ctx, c.users.get(ctx.principal, ctx.id));
        submitForm(ctx, view, {
            c.users.update(ctx.principal, ctx.id, versionOf(ctx), (ref User u) {
                readInto(ctx.req.form, view.fields, u);
            });
            ctx.redirect("/users?done=saved");
        });
    }

    private void removeUser(ref WebContext ctx) {
        c.users.remove(ctx.principal, ctx.id);
        ctx.redirect("/users?done=deleted");
    }

    private void resetPassword(ref WebContext ctx) { showPassword(ctx, c.users.resetPassword(ctx.principal, ctx.id)); }

    /// The only time the generated password can be seen.
    private void showPassword(ref WebContext ctx, Issued issued) {
        auto page = ctx.page;
        () @trusted { ctx.res.render!("issued.dt", page, issued); }();
    }

    private void userDetails(ref WebContext ctx) {
        const page = ctx.page;
        auto u = c.users.get(ctx.principal, ctx.id);
        DetailsView v;
        v.title = u.username;
        v.sub = u.displayName;
        v.lines = [Line(page.t("status"), state(page, u)), Line(page.t("email"), Cell(u.email)),
            Line(page.t("role"), Cell(page.role(u.role))), Line(page.t("lastLogin"), Cell(timeText(u.lastLoginAt)))];
        foreach (r; c.roles.list(ctx.principal)) if (r.role.name == u.role) v.lines ~= rightLines(page, r.role);
        v.lines ~= Line(page.t("lastChanged"), Cell(timeText(u.modifiedAt), "", u.modifiedBy));
        v.actions = [Action("/users/" ~ u.id, "pencil", page.t("edit"))];
        sendDetails(ctx, v);
    }

    // --- Roles and rights ----------------------------------------------------------------------

    /// Matrix of roles and rights.
    private void roles(ref WebContext ctx) {
        auto page = ctx.page;
        page.title = page.t("navRoles");
        auto list = c.roles.list(ctx.principal);
        immutable canCreate = ctx.principal.has(Scope.Roles);
        () @trusted { ctx.res.render!("roles.dt", page, list, allRights, canCreate); }();
    }

    private FormView roleForm(ref WebContext ctx, const RoleDefinition r) {
        const page = ctx.page;
        FormView v;
        v.isNew = !r.id.length;
        v.path = "/roles" ~ (v.isNew ? "" : "/" ~ r.id);
        v.back = "/roles";
        v.version_ = r.version_;
        v.editable = ctx.principal.has(Scope.Roles) && (v.isNew || !r.builtIn) && covers(ctx.principal.scopes, r.rights);
        Option[] options;
        foreach (right; allRights) options ~= Option(code(right), page.right(right), false, !ctx.principal.has(right));
        v.fields = [
            Field("name", page.t("role"), "text", v.isNew, v.isNew ? page.t("errorRoleName") : "", null, "", "", !v.isNew),
            Field("description", page.t("description"), "area"),
            Field("rights", page.t("rights"), "rights", true, page.t("errorRights"), options)
        ];
        showRecord(v.fields, r);
        if (!v.isNew && v.editable)
            v.remove = Action(v.path, "trash", page.t("delete"), page.t("confirmDelete", r.name));
        return v;
    }

    private void newRole(ref WebContext ctx) {
        if (!ctx.principal.has(Scope.Roles)) throw forbidden();
        RoleDefinition r;
        r.rights = [Scope.Display];
        sendForm(ctx, ctx.page.t("create") ~ ": " ~ ctx.page.t("role"), roleForm(ctx, r));
    }

    private void role(ref WebContext ctx) {
        auto r = c.roles.get(ctx.principal, ctx.id).role;
        ctx.page.details = "/roles/" ~ ctx.id ~ "/details";
        sendForm(ctx, ctx.page.role(r.name), roleForm(ctx, r));
    }

    private void createRole(ref WebContext ctx) {
        RoleDefinition r;
        auto view = roleForm(ctx, r);
        submitForm(ctx, view, {
            readInto(ctx.req.form, view.fields, r);
            c.roles.create(ctx.principal, r);
            ctx.redirect("/roles?done=saved");
        });
    }

    private void updateRole(ref WebContext ctx) {
        auto view = roleForm(ctx, c.roles.get(ctx.principal, ctx.id).role);
        submitForm(ctx, view, {
            c.roles.update(ctx.principal, ctx.id, versionOf(ctx), (ref RoleDefinition r) {
                readInto(ctx.req.form, view.fields, r);
            });
            ctx.redirect("/roles?done=saved");
        });
    }

    private void removeRole(ref WebContext ctx) {
        c.roles.remove(ctx.principal, ctx.id);
        ctx.redirect("/roles?done=deleted");
    }

    private void roleDetails(ref WebContext ctx) {
        const page = ctx.page;
        auto r = c.roles.get(ctx.principal, ctx.id);
        DetailsView v;
        v.title = page.role(r.role.name);
        v.sub = r.role.builtIn ? page.t("builtIn") : r.role.description;
        v.lines = Line(page.t("navUsers"), Cell(r.users.to!string)) ~ rightLines(page, r.role);
        if (!r.role.builtIn)
            v.lines ~= Line(page.t("lastChanged"), Cell(timeText(r.role.modifiedAt), "", r.role.modifiedBy));
        sendDetails(ctx, v);
    }

    private static Line[] rightLines(const Page page, const RoleDefinition role) {
        Line[] result;
        foreach (i, right; role.rights) result ~= Line(i ? "" : page.t("rights"), Cell(page.right(right)));
        return result;
    }

    // --- Audit log -----------------------------------------------------------------------------

    private void audit(ref WebContext ctx) {
        auto page = ctx.page;
        ListView v;
        v.path = "/audit";
        v.searchable = false;
        v.headers = [page.t("time"), page.t("actor"), page.t("action"), page.t("target"), page.t("result")];
        sendList(ctx, page.t("navAudit"), v, c.audit.recent(ctx.principal), (AuditEntry e) => Row("", "", "", [
            Cell(timeText(e.createdAt)), Cell(e.actor), Cell(e.action), Cell(e.target),
            e.success ? Cell(page.t("success"), "green") : Cell(page.t("failure"), "red")]));
    }
}
