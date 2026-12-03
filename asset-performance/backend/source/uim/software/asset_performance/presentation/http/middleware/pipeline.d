/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.middleware.pipeline;

import std.algorithm.searching : canFind, startsWith;
import core.time : MonoTime;
import vibe.core.log;
import vibe.http.server;
import vibe.http.router : URLRouter;
import uim.software.asset_performance.infrastructure.monitoring;

@safe:

enum contentSecurityPolicy = "default-src 'self'; "
    ~ "script-src 'self' 'unsafe-eval' https://sdk.openui5.org; "
    ~ "style-src 'self' 'unsafe-inline' https://sdk.openui5.org; "
    ~ "img-src 'self' data: https://sdk.openui5.org; "
    ~ "font-src 'self' data: https://sdk.openui5.org; "
    ~ "connect-src 'self' https://sdk.openui5.org; "
    ~ "frame-ancestors 'none'; base-uri 'self'; form-action 'self'";

/// Outermost request handler: security headers, CORS, metrics, access log.
HTTPServerRequestDelegateS pipeline(URLRouter router, Metrics metrics, string[] corsOrigins) {
    return (scope HTTPServerRequest req, scope HTTPServerResponse res) @safe {
        immutable started = MonoTime.currTime;
        res.headers["X-Content-Type-Options"] = "nosniff";
        res.headers["X-Frame-Options"] = "DENY";
        res.headers["Referrer-Policy"] = "no-referrer";
        res.headers["Content-Security-Policy"] = contentSecurityPolicy;

        immutable origin = req.headers.get("Origin", "");
        if (origin.length && (corsOrigins.canFind("*") || corsOrigins.canFind(origin))) {
            res.headers["Access-Control-Allow-Origin"] = origin;
            res.headers["Vary"] = "Origin";
            res.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type, Accept-Language";
            res.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS";
            res.headers["Access-Control-Max-Age"] = "600";
        }
        if (req.method == HTTPMethod.OPTIONS) {
            res.statusCode = 204;
            res.writeVoidBody();
        } else {
            router.handleRequest(req, res);
        }

        immutable micros = (MonoTime.currTime - started).total!"usecs";
        metrics.recordRequest(res.statusCode, micros);
        if (req.requestPath.toString.startsWith("/api/"))
            logInfo("%s %s -> %d (%d ms)", req.method, req.requestPath.toString, res.statusCode, micros / 1000);
    };
}
