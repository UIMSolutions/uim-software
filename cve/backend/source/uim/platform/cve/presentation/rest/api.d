module uim.platform.cve.presentation.rest.api;

import core.time : seconds;
import std.algorithm.comparison : min;
import std.conv : to;
import std.meta : AliasSeq;
import std.typecons : tuple;
import vibe.data.json : Json;
import vibe.http.common : Cookie;
import vibe.http.router : URLRouter;
import uim.platform.cve.application.dtos;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.configuration : supportedLanguages;
import uim.platform.cve.ports.usecases : UseCases;
import uim.platform.cve.presentation.http.guard;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.rest.json_mapper;
import uim.platform.cve.presentation.rest.openapi : openApi;
import uim.platform.cve.presentation.rest.pipeline;

@safe:

private enum api = "/api/v1/";
private enum sessionCookie = "cve_session";

/// Members a client may set; everything else in a request is ignored.
private template writable(T) {
    static if (is(T == Vulnerability))
        immutable string[] writable = ["cveId", "title", "description", "cvssVector", "cwe", "product",
            "fixedVersion", "reference", "publishedOn", "exploited", "status"];
    else static if (is(T == Asset))
        immutable string[] writable = ["name", "product", "productVersion", "owner", "criticality"];
    else static if (is(T == Finding))
        immutable string[] writable = ["vulnerabilityId", "assetId", "status", "assignee", "dueOn", "comment"];
}

/// JSON API under /api/v1.
class RestApi {
    private Services s;
    private UseCases c;

    this(Services s, URLRouter router, Guard guard) {
        this.s = s;
        this.c = s.cases;
        auto p = new ApiPipeline(s, guard);
        router.get(api ~ "health", p.handle(Access.open, (ref ctx) { ctx.send(Json(["status": Json("up")])); }));
        router.get(api ~ "openapi.json", p.handle(Access.open, (ref ctx) { ctx.send(openApi); }));

        router.get(api ~ "auth/config", p.handle(Access.open, &config));
        router.get(api ~ "auth/me", p.handle(Access.signedIn, &me));
        if (s.local) {
            router.post(api ~ "auth/login", p.handle(Access.open, &login, true));
            router.post(api ~ "auth/refresh", p.handle(Access.open, &refresh));
            router.post(api ~ "auth/logout", p.handle(Access.open, &logout));
            router.post(api ~ "auth/password", p.handle(Access.signedIn, &password, true));
            router.patch(api ~ "auth/me", p.handle(Access.signedIn, &updateMe));

            router.get(api ~ "users", p.handle(Access.full, &users));
            router.post(api ~ "users", p.handle(Access.full, &createUser));
            router.patch(api ~ "users/:id", p.handle(Access.full, &updateUser));
            router.delete_(api ~ "users/:id", p.handle(Access.full, &removeUser));
            router.post(api ~ "users/:id/password", p.handle(Access.full, &resetPassword));

            router.get(api ~ "roles", p.handle(Access.full, &roles));
            router.post(api ~ "roles", p.handle(Access.full, &createRole));
            router.get(api ~ "roles/:id", p.handle(Access.full, &readRole));
            router.patch(api ~ "roles/:id", p.handle(Access.full, &updateRole));
            router.delete_(api ~ "roles/:id", p.handle(Access.full, &removeRole));
        }
        router.get(api ~ "audit", p.handle(Access.full, &auditLog));
        router.get(api ~ "overview", p.handle(Access.full, &showOverview));

        router.get(api ~ "vulnerabilities", p.handle(Access.full, (ref ctx) {
            page(ctx, c.queries.vulnerabilities(ctx.principal, ctx.query("search"), ctx.query("severity"),
                ctx.query("status")), (Vulnerability v) => view(v));
        }));
        router.get(api ~ "assets", p.handle(Access.full, (ref ctx) {
            page(ctx, c.queries.assets(ctx.principal, ctx.query("search")), (Asset a) => view(a));
        }));
        router.get(api ~ "findings", p.handle(Access.full, (ref ctx) {
            page(ctx, c.queries.findings(ctx.principal, ctx.query("search"), ctx.query("status"),
                ctx.query("vulnerabilityId")), (FindingView f) => view(f));
        }));
        static foreach (T; AliasSeq!(Vulnerability, Asset, Finding)) {
            router.post(api ~ T.collection, p.handle(Access.full, &create!T));
            router.get(api ~ T.collection ~ "/:id", p.handle(Access.full, &read!T));
            router.patch(api ~ T.collection ~ "/:id", p.handle(Access.full, &update!T));
            router.delete_(api ~ T.collection ~ "/:id", p.handle(Access.full, &remove!T));
        }
        router.any("/api/*", p.handle(Access.open, (ref ctx) { throw notFound(); }));
    }

    // --- Authentication ------------------------------------------------------------------------

    private void config(ref ApiContext ctx) {
        auto languages = Json.emptyArray;
        foreach (l; supportedLanguages) languages ~= Json(l);
        ctx.send(Json(["mode": Json(s.config.auth.mode), "language": Json(ctx.language), "languages": languages,
            "minPasswordLength": Json(s.config.auth.minPasswordLength)]));
    }

    private void login(ref ApiContext ctx) {
        sendLogin(ctx, c.authentication.login(ctx.text("username"), ctx.text("password")));
    }

    /// Uses the session cookie: the JSON content type and SameSite=Strict keep foreign websites out.
    private void refresh(ref ApiContext ctx) {
        ctx.content;
        try sendLogin(ctx, c.authentication.refresh(ctx.req.cookies.get(sessionCookie, "")));
        catch (CveException e) {
            setCookie(ctx, "", 0);
            throw e;
        }
    }

    private void logout(ref ApiContext ctx) {
        ctx.content;
        c.authentication.logout(ctx.req.cookies.get(sessionCookie, ""));
        setCookie(ctx, "", 0);
        ctx.done();
    }

    private void password(ref ApiContext ctx) {
        sendLogin(ctx, c.authentication.changePassword(ctx.principal, ctx.text("currentPassword"),
            ctx.text("newPassword")));
    }

    private void me(ref ApiContext ctx) {
        auto j = Json(["username": Json(ctx.principal.username), "displayName": Json(ctx.principal.displayName),
            "mustChangePassword": Json(ctx.principal.mustChangePassword), "email": Json(""), "language": Json("")]);
        auto scopes = Json.emptyArray;
        auto rights = Json.emptyArray;
        foreach (r; ctx.principal.scopes) rights ~= Json(code(r));
        j["rights"] = rights;
        // Coarse permissions for clients that were written before there were single rights.
        with (Scope) foreach (group; [tuple("Display", [Display]), tuple("Edit", [Vulnerabilities, Assets, Findings]),
                tuple("Approve", [Approve]), tuple("Admin", s.local ? [Users, Audit] : [Audit])])
            if (covers(ctx.principal.scopes, group[1])) scopes ~= Json(group[0]);
        j["scopes"] = scopes;
        if (s.local) {
            auto u = c.authentication.profile(ctx.principal);
            j["email"] = u.email;
            j["language"] = u.language;
            j["role"] = u.role;
        }
        ctx.send(j);
    }

    private void updateMe(ref ApiContext ctx) {
        auto j = ctx.content;
        c.authentication.updateProfile(ctx.principal, (ref User u) {
            readInto(j, u, ["displayName", "email", "language"]);
        });
        me(ctx);
    }

    /// The access token goes to the script, which keeps it in memory; the refresh token is out of its reach.
    private void sendLogin(ref ApiContext ctx, Login l) {
        if (l.refreshToken.length) setCookie(ctx, l.refreshToken, l.expiresAt - s.clock.now);
        ctx.send(Json(["accessToken": Json(l.accessToken), "tokenType": Json("Bearer"),
            "expiresIn": Json(s.config.auth.accessTokenMinutes * 60)]));
    }

    private void setCookie(ref ApiContext ctx, string value, long maxAge) {
        auto cookie = new Cookie;
        cookie.value = value;
        cookie.path = api ~ "auth";
        cookie.httpOnly = true;
        cookie.secure = ctx.https;
        cookie.sameSite = Cookie.SameSite.strict;
        cookie.maxAge = maxAge.seconds;
        ctx.res.cookies[sessionCookie] = cookie;
    }

    // --- User management -----------------------------------------------------------------------

    private void users(ref ApiContext ctx) {
        page(ctx, c.users.list(ctx.principal, ctx.query("search")), (User u) => view(u));
    }

    private void createUser(ref ApiContext ctx) {
        User u;
        readInto(ctx.content, u, ["username", "displayName", "email", "language", "role"]);
        sendIssued(ctx, c.users.create(ctx.principal, u), 201);
    }

    private void updateUser(ref ApiContext ctx) {
        auto j = ctx.content;
        ctx.send(view(c.users.update(ctx.principal, ctx.id, ctx.expectedVersion, (ref User u) {
            readInto(j, u, ["displayName", "email", "language", "role", "active"]);
        })));
    }

    private void removeUser(ref ApiContext ctx) {
        c.users.remove(ctx.principal, ctx.id);
        ctx.done();
    }

    private void resetPassword(ref ApiContext ctx) {
        sendIssued(ctx, c.users.resetPassword(ctx.principal, ctx.id), 200);
    }

    private void sendIssued(ref ApiContext ctx, Issued issued, int status) {
        ctx.send(Json(["user": view(issued.user), "password": Json(issued.password)]), status);
    }

    // --- Roles ---------------------------------------------------------------------------------

    private void roles(ref ApiContext ctx) {
        page(ctx, c.roles.list(ctx.principal), (RoleView v) => view(v));
    }

    private void readRole(ref ApiContext ctx) { ctx.send(view(c.roles.get(ctx.principal, ctx.id))); }

    private void createRole(ref ApiContext ctx) {
        RoleDefinition r;
        readInto(ctx.content, r, ["name", "description", "rights"]);
        auto created = c.roles.create(ctx.principal, r);
        ctx.res.headers["Location"] = api ~ "roles/" ~ created.id;
        ctx.send(view(RoleView(created)), 201);
    }

    private void updateRole(ref ApiContext ctx) {
        auto j = ctx.content;
        c.roles.update(ctx.principal, ctx.id, ctx.expectedVersion, (ref RoleDefinition r) {
            readInto(j, r, ["description", "rights"]);
        });
        readRole(ctx);
    }

    private void removeRole(ref ApiContext ctx) {
        c.roles.remove(ctx.principal, ctx.id);
        ctx.done();
    }

    private void auditLog(ref ApiContext ctx) {
        page(ctx, c.audit.recent(ctx.principal), (AuditEntry e) => Json(["at": Json(e.createdAt), "actor": Json(e.actor),
            "action": Json(e.action), "target": Json(e.target), "success": Json(e.success)]));
    }

    // --- Vulnerabilities, assets, findings -----------------------------------------------------

    private void create(T)(ref ApiContext ctx) {
        T r;
        readInto(ctx.content, r, writable!T);
        auto created = c.records!T.create(ctx.principal, r);
        ctx.res.headers["Location"] = api ~ T.collection ~ "/" ~ created.id;
        send(ctx, created, 201);
    }

    private void read(T)(ref ApiContext ctx) {
        send(ctx, c.records!T.get(ctx.principal, ctx.id));
    }

    private void update(T)(ref ApiContext ctx) {
        auto j = ctx.content;
        send(ctx, c.records!T.update(ctx.principal, ctx.id, ctx.expectedVersion, (ref T r) {
            readInto(j, r, writable!T);
        }));
    }

    private void remove(T)(ref ApiContext ctx) {
        c.records!T.remove(ctx.principal, ctx.id);
        ctx.done();
    }

    private void send(T)(ref ApiContext ctx, T r, int status = 200) {
        static if (is(T == Finding)) ctx.send(view(c.queries.finding(ctx.principal, r.id)), status);
        else ctx.send(view(r), status);
    }

    private void showOverview(ref ApiContext ctx) {
        auto o = c.queries.overview(ctx.principal);
        auto bySeverity = Json.emptyObject;
        foreach (i, n; o.openBySeverity) bySeverity[code(cast(Severity) i)] = n;
        auto next = Json.emptyArray;
        foreach (f; o.next) next ~= view(f);
        ctx.send(Json(["vulnerabilities": Json(o.vulnerabilities), "assets": Json(o.assets),
            "exploited": Json(o.exploited), "openFindings": Json(o.openFindings),
            "overdueFindings": Json(o.overdueFindings), "myFindings": Json(o.myFindings),
            "openBySeverity": bySeverity, "next": next]));
    }

    private Json view(T)(T r) if (is(T == Vulnerability) || is(T == Asset)) { return toJson(r); }
    
    private Json view(FindingView f) {
        auto j = toJson(f.finding);
        j["cveId"] = f.vulnerability.cveId;
        j["title"] = f.vulnerability.title;
        j["severity"] = code(f.vulnerability.severity);
        j["cvssScore"] = f.vulnerability.cvssScore;
        j["assetName"] = f.asset.name;
        j["overdue"] = f.overdue;
        return j;
    }

    private Json view(RoleView v) {
        auto j = toJson(v.role);
        j["builtIn"] = v.role.builtIn;
        j["users"] = v.users;
        return j;
    }

    /// Never contains the password hash.
    private Json view(User u) {
        return Json(["id": Json(u.id), "version": Json(u.version_), "username": Json(u.username),
            "displayName": Json(u.displayName), "email": Json(u.email), "language": Json(u.language),
            "role": Json(u.role), "active": Json(u.active), "locked": Json(u.lockedUntil > s.clock.now),
            "mustChangePassword": Json(u.mustChangePassword), "lastLoginAt": Json(u.lastLoginAt)]);
    }

    /// { count, items } with ?skip and ?top (default 100, at most 500).
    private void page(T)(ref ApiContext ctx, T[] records, scope Json delegate(T) @safe convert) {
        size_t number(string name, size_t fallback) {
            auto q = ctx.query(name);
            if (!q.length) return fallback;
            try return q.to!uint;
            catch (Exception) throw invalid(FieldError(name, "errorValue"));
        }
        immutable skip = min(number("skip", 0), records.length);
        immutable end = min(skip + min(number("top", 100), 500), records.length);
        auto items = Json.emptyArray;
        foreach (r; records[skip .. end]) items ~= convert(r);
        ctx.send(Json(["count": Json(cast(long) records.length), "items": items]));
    }
}
