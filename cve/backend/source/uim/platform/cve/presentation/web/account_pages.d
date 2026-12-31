module uim.platform.cve.presentation.web.account_pages;

import std.algorithm.searching : canFind;
import std.conv : to;
import vibe.http.router : URLRouter;
import vibe.http.server : render;
import uim.platform.cve.domain;
import uim.platform.cve.infrastructure.configuration : languageNames, supportedLanguages;
import uim.platform.cve.ports.usecases : IAuthentication;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.web.form_mapper;
import uim.platform.cve.presentation.web.models;
import uim.platform.cve.presentation.web.pipeline;
import uim.platform.cve.presentation.web.rendering;

@safe:

/// Sign-in, language, own profile and password.
class AccountPages {
    private Services s;
    private IAuthentication authentication;

    this(Services s, URLRouter router, WebPipeline p) {
        this.s = s;
        authentication = s.cases.authentication;
        router.get("/login", p.handle(WebAccess.open, (ref ctx) { showLogin(ctx, "", ""); }));
        router.post("/login", p.handle(WebAccess.open, &login, true));
        router.post("/logout", p.handle(WebAccess.open, &logout));
        router.post("/language", p.handle(WebAccess.open, &language));
        router.get("/profile", p.handle(WebAccess.full, &profile));
        router.put("/profile", p.handle(WebAccess.full, &saveProfile));
        router.get("/password", p.handle(WebAccess.signedIn, (ref ctx) {
            sendForm(ctx, ctx.page.t("changePassword"), passwordForm(ctx));
        }));
        router.put("/password", p.handle(WebAccess.signedIn, &savePassword, true));
    }

    private void showLogin(ref WebContext ctx, string username, string error) {
        auto page = ctx.page;
        page.title = page.t("signIn");
        string next = safePath(ctx.req.form.get("next", ctx.query("next")));
        if (ctx.partial) () @trusted { ctx.res.render!("login_form.dt", page, username, next, error); }();
        else () @trusted { ctx.res.render!("login.dt", page, username, next, error); }();
    }

    private void login(ref WebContext ctx) {
        auto username = formText(ctx.req.form, "username");
        try {
            ctx.startSession(authentication.login(username, ctx.req.form.get("password", "")), s.clock.now);
            ctx.redirect(safePath(ctx.req.form.get("next", "")));
        } catch (CveException e) {
            if (e.kind != ErrorKind.unauthenticated) throw e;
            ctx.res.statusCode = 401;
            showLogin(ctx, username, ctx.page.t(e.messageKey));
        }
    }

    private void logout(ref WebContext ctx) {
        authentication.logout(ctx.session);
        ctx.endSession();
        ctx.redirect("/login");
    }

    /// Remembers the language on this device and, when signed in, in the profile.
    private void language(ref WebContext ctx) {
        auto wanted = formText(ctx.req.form, "language");
        if (!supportedLanguages.canFind(wanted)) throw invalid(FieldError("language", "errorValue"));
        ctx.setLanguage(wanted);
        try authentication.updateProfile(authentication.resume(ctx.session), (ref User u) { u.language = wanted; });
        catch (CveException e) if (e.kind != ErrorKind.unauthenticated) throw e;
        ctx.refresh();
    }

    private FormView profileForm(ref WebContext ctx) {
        auto t = (string key) => ctx.page.t(key);
        FormView v;
        v.path = "/profile";
        v.back = "/";
        v.fields = [
            Field("username", t("username"), "text", false, "", null, "", "", true),
            Field("displayName", t("displayName"), "text", true),
            Field("email", t("email"), "email"),
            Field("language", t("language"), "select", false, "", languageOptions(ctx.page))
        ];
        auto user = authentication.profile(ctx.principal);
        showRecord(v.fields, user);
        return v;
    }

    private void profile(ref WebContext ctx) { sendForm(ctx, ctx.page.t("profile"), profileForm(ctx)); }

    private void saveProfile(ref WebContext ctx) {
        auto form = profileForm(ctx);
        submitForm(ctx, form, {
            authentication.updateProfile(ctx.principal, (ref User u) { readInto(ctx.req.form, form.fields, u); });
            ctx.redirect("/profile?done=saved");
        });
    }

    private FormView passwordForm(ref WebContext ctx) {
        auto t = (string key) => ctx.page.t(key);
        FormView v;
        v.path = "/password";
        v.back = "/";
        v.hint = ctx.page.t("passwordHint", s.config.auth.minPasswordLength.to!string);
        if (ctx.principal.mustChangePassword) v.hint = t("errorChangePassword") ~ " " ~ v.hint;
        v.fields = [
            Field("currentPassword", t("currentPassword"), "password", true),
            Field("newPassword", t("newPassword"), "password", true),
            Field("repeatPassword", t("repeatPassword"), "password", true)
        ];
        return v;
    }

    private void savePassword(ref WebContext ctx) {
        submitForm(ctx, passwordForm(ctx), {
            auto f = ctx.req.form;
            if (f.get("newPassword", "") != f.get("repeatPassword", ""))
                throw invalid(FieldError("repeatPassword", "passwordMismatch"));
            ctx.startSession(authentication.changePassword(ctx.principal, f.get("currentPassword", ""),
                f.get("newPassword", "")), s.clock.now);
            ctx.redirect(ctx.principal.mustChangePassword ? "/" : "/profile?done=saved");
        });
    }
}

Option[] languageOptions(const Page page) {
    auto result = [Option("", page.t("browserLanguage"))];
    foreach (l; languageNames) result ~= Option(l[0], l[1]);
    return result;
}
