/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module app;

import std.algorithm.comparison : max;
import core.time : seconds;
import vibe.core.core : runApplication;
import vibe.core.log : logError, logInfo;
import vibe.http.server : HTTPServerSettings, listenHTTP;
import uim.platform.bw;

int main(string[] args) {
    if (runCli(args))
        return 0;

    Container container;
    try {
        auto config = loadConfig();
        configureLogging(config.logLevel);
        container = buildContainer(config);
        bootstrapIdentities(container);
        seedDemoData(container);
    } catch (BwException e) {
        logError("Startup failed: %s", new MessageCatalogs().text("en", e.messageKey, e.args));
        return 1;
    } catch (Exception e) {
        logError("Startup failed: %s", e.msg);
        return 1;
    }
    auto config = container.config;
    auto housekeeping = startHousekeeping(container.tokens, () @safe { runHousekeeping(container); },
        max(10, config.warehouse.schedulerSeconds).seconds);

    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.server.host];
    settings.port = config.server.port;
    // Uploads of the file storage need the largest file plus the multipart overhead; everything else stays small.
    settings.maxRequestSize = max(1024UL * 1024, cast(ulong) (config.files.maxFileMb + 1) << 20);
    settings.serverString = "uim-bw";
    configureWebSessions(settings);

    listenHTTP(settings, buildRouter(container));

    logInfo("Business Warehouse service %s", serviceVersion);
    logInfo("  listening : http://%s:%s", config.server.host, config.server.port);
    logInfo("  config    : %s", config.configSource);
    logInfo("  storage   : %s", container.store.kind);
    logInfo("  files     : %s (max %s MB per file)", container.blobs.kind, config.files.maxFileMb);
    logInfo("  auth      : %s (JWT)", container.tokens.mode);
    logInfo("  engine    : %s analytic engine, scheduler every %ss", container.operations.runtimeKind,
        max(10, config.warehouse.schedulerSeconds));
    logInfo("  tenants   : %s registered, provider '%s'", container.tenantDirectory.ids().length,
        container.tenantDirectory.providerTenant);
    logInfo("  frontend  : %s", config.server.frontendPath);
    logInfo("  web UI    : http://%s:%s/ui/", config.server.host, config.server.port);
    logInfo("  API docs  : /api/v1/openapi.json");
    return runApplication();
}
