/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.presentation.http.router;

import std.file : exists;
import std.path : absolutePath, buildPath;
import vibe.core.log : logWarn;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.etd.domain;
import uim.platform.etd.infrastructure.container : Container;
import uim.platform.etd.presentation.http.controllers;
import uim.platform.etd.presentation.http.pipeline;
import uim.platform.etd.presentation.http.security;

@safe:

/// Builds the HTTP router: API resources first, then the Fiori frontend as static files.
URLRouter buildRouter(Container c) {
    auto router = new URLRouter;
    auto api = new ApiPipeline(c);

    router.match(HTTPMethodOptions, "/api/*", &api.preflight);

    new SystemController(c).registerRoutes(router, api);
    new AuthController(c).registerRoutes(router, api);
    new IamController(c.iam, c.clock).registerRoutes(router, api);
    static foreach (T; BusinessEntities)
        new EntityController!T(c.useCase!T).registerRoutes(router, api);

    // Unknown API routes → JSON 404 instead of the static file handler.
    router.any("/api/*", api.open((ref ApiContext ctx) @safe {
        throw new NotFoundException("route", ctx.req.requestPath.toString);
    }));

    auto frontend = c.config.server.frontendPath;
    if ((() @trusted => exists(buildPath(frontend, "index.html")))()) {
        auto settings = new HTTPFileServerSettings;
        settings.maxAge = 0.seconds;
        settings.preWriteCallback = (scope HTTPServerRequest req, scope HTTPServerResponse res, ref string path) @safe {
            applySecurityHeaders(c.config.server, req, res, frontendContentPolicy);
        };
        router.get("/", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/index.html"); });
        auto files = serveStaticFiles(frontend, settings);
        router.get("*", (HTTPServerRequest req, HTTPServerResponse res) @safe {
            if (!isPrivateFile(req.requestPath.toString)) files(req, res);
        });
    } else {
        logWarn("Frontend not found at %s - serving the API only", (() @trusted => absolutePath(frontend))());
    }
    return router;
}

private import core.time : seconds;
private import vibe.http.common : HTTPMethod;
private enum HTTPMethodOptions = HTTPMethod.OPTIONS;
