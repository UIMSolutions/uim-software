/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module app;

import core.time : minutes;
import vibe.core.core : runApplication;
import vibe.core.log : logError, logInfo;
import vibe.http.server : HTTPServerSettings, listenHTTP;
import uim.platform.ps;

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
        runHousekeeping(container);     // work items that became overdue while the service was down
    } catch (PsException e) {
        logError("Startup failed: %s", new MessageCatalogs().text("en", e.messageKey, e.args));
        return 1;
    } catch (Exception e) {
        logError("Startup failed: %s", e.msg);
        return 1;
    }
    auto config = container.config;
    auto housekeeping = startHousekeeping(container.tokens, () @safe { runHousekeeping(container); },
        config.lifecycle.housekeepingMinutes.minutes);

    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.server.host];
    settings.port = config.server.port;
    settings.maxRequestSize = 1024 * 1024;
    settings.serverString = "uim-ps";
    configureWebSessions(settings, container.clock, config.server.secureCookies);

    listenHTTP(settings, buildRouter(container));

    logInfo("Project System service %s", serviceVersion);
    logInfo("  listening : http://%s:%s", config.server.host, config.server.port);
    logInfo("  config    : %s", config.configSource);
    logInfo("  storage   : %s", container.store.kind);
    logInfo("  auth      : %s (JWT)", container.tokens.mode);
    logInfo("  tenants   : %s registered, provider '%s'", container.tenantDirectory.ids().length,
        container.tenantDirectory.providerTenant);
    logInfo("  frontend  : %s", config.server.frontendPath);
    logInfo("  web UI    : http://%s:%s/ui/", config.server.host, config.server.port);
    logInfo("  API docs  : /api/v1/openapi.json");
    return runApplication();
}
