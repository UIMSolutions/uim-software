/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module app;

import vibe.core.core : runApplication;
import vibe.core.log : logInfo;
import vibe.http.server : HTTPServerSettings, listenHTTP;
import uim.platform.defense;

int main(string[] args) {
    if (runCli(args))
        return 0;

    auto config = loadConfig();
    configureLogging(config.logLevel);

    auto container = buildContainer(config);
    bootstrapIdentities(container);
    seedDemoData(container);
    startHousekeeping(container.tokens);

    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.server.host];
    settings.port = config.server.port;
    settings.maxRequestSize = 1024 * 1024;
    settings.serverString = "uim-defense";
    configureWebSessions(settings);

    listenHTTP(settings, buildRouter(container));

    logInfo("Defense & Security service %s", serviceVersion);
    logInfo("  listening : http://%s:%s", config.server.host, config.server.port);
    logInfo("  config    : %s", config.configSource);
    logInfo("  storage   : %s", container.store.kind);
    logInfo("  auth      : %s (JWT)", container.tokens.mode);
    logInfo("  frontend  : %s", config.server.frontendPath);
    logInfo("  web UI    : http://%s:%s/ui/", config.server.host, config.server.port);
    logInfo("  API docs  : /api/v1/openapi.json");
    return runApplication();
}
