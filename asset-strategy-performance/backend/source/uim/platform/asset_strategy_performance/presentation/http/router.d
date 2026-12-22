/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.router;

import std.file : exists;
import std.path : absolutePath, buildPath;
import vibe.core.log : logWarn;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.infrastructure.container : Container;
import uim.platform.asset_strategy_performance.presentation.http.controllers;
import uim.platform.asset_strategy_performance.presentation.http.pipeline;
import uim.platform.asset_strategy_performance.presentation.web.controller : WebController;

@safe:

/// Builds the HTTP router: API resources first, then the tabler.io web UI (/ui), then the Fiori frontend as static files.
URLRouter buildRouter(Container c) {
    auto router = new URLRouter;
    auto api = new ApiPipeline(c);

    router.match(HTTPMethodOptions, "/api/*", &api.preflight);

    new SystemController(c).registerRoutes(router, api);
    new AuthController(c).registerRoutes(router, api);
    new IamController(c.iam, c.roleManagement).registerRoutes(router, api);
    new TenantController(c.tenants).registerRoutes(router, api);
    new FileController(c.files).registerRoutes(router, api);
    static foreach (T; BusinessEntities)
        new EntityController!T(c.useCase!T).registerRoutes(router, api);

    // Unknown API routes → JSON 404 instead of the static file handler.
    router.any("/api/*", api.open((ref ApiContext ctx) @safe {
        throw new NotFoundException("route", ctx.req.requestPath.toString);
    }));

    // Server-side rendered tabler.io UI (Diet templates).
    new WebController(c).registerRoutes(router);

    auto frontend = c.config.server.frontendPath;
    if ((() @trusted => exists(buildPath(frontend, "index.html")))()) {
        auto settings = new HTTPFileServerSettings;
        settings.maxAge = 0.seconds;
        settings.preWriteCallback = (scope HTTPServerRequest req, scope HTTPServerResponse res, ref string path) @safe {
            res.headers["X-Content-Type-Options"] = "nosniff";
            res.headers["X-Frame-Options"] = "SAMEORIGIN";
            res.headers["Referrer-Policy"] = "same-origin";
        };
        router.get("/", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/index.html"); });
        router.get("*", serveStaticFiles(frontend, settings));
    } else {
        logWarn("Frontend not found at %s - serving the API only", (() @trusted => absolutePath(frontend))());
    }
    return router;
}

private import core.time : seconds;
private import vibe.http.common : HTTPMethod;
private enum HTTPMethodOptions = HTTPMethod.OPTIONS;
