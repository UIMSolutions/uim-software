module uim.platform.cve.presentation.http.router;

import core.time : seconds;
import std.file : exists;
import std.path : buildPath;
import vibe.core.log : logWarn;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerRequestDelegateS, HTTPServerResponse;
import uim.platform.cve.presentation.http.guard;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.rest.api : RestApi;
import uim.platform.cve.presentation.web : pagePolicy, WebPages;

@safe:

URLRouter buildRouter(Services s) {
    auto router = new URLRouter;
    auto guard = new Guard(s);
    new RestApi(s, router, guard);

    auto files(string directory, string prefix, string policy) {
        auto settings = new HTTPFileServerSettings;
        settings.serverPathPrefix = prefix;
        settings.maxAge = 0.seconds;
        settings.preWriteCallback = (scope HTTPServerRequest req, scope HTTPServerResponse res, ref string) @trusted {
            securityHeaders(res, guard.isHttps(req));
            res.headers["Content-Security-Policy"] = policy;
            // Revalidate by ETag, so that a new version is used at once.
            res.headers["Cache-Control"] = "no-cache";
        };
        return serveStaticFiles(directory, settings);
    }

    if (s.local) {
        router.get("/static/*", files(s.config.server.publicPath, "/static/", pagePolicy));
        new WebPages(s, router, guard);
    } else router.get("/", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/index.html"); });

    immutable frontend = s.config.server.frontendPath;
    if (!frontend.length) return router;
    if (!(() @trusted => exists(buildPath(frontend, "index.html")))()) {
        logWarn("No OpenUI5 app at %s", frontend);
        return router;
    }
    // UI5 inserts inline styles; scripts come from this server and the OpenUI5 CDN only.
    enum ui5 = "https://sdk.openui5.org";
    enum policy = "default-src 'self'; script-src 'self' " ~ ui5 ~ "; style-src 'self' 'unsafe-inline' " ~ ui5
        ~ "; font-src 'self' data: " ~ ui5 ~ "; img-src 'self' data: " ~ ui5 ~ "; connect-src 'self' " ~ ui5
        ~ "; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'";
    // Only the files of the app: not package.json, tests or node_modules.
    foreach (path; ["/index.html", "/Component.js", "/manifest.json", "/css/*", "/controller/*", "/i18n/*",
            "/model/*", "/view/*"])
        router.get(path, files(frontend, "/", policy));
    return router;
}
