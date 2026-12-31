/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module app;

import vibe.core.core : runApplication;
import vibe.core.log : logError, logInfo;
import vibe.http.server : HTTPServerSettings, listenHTTP;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import uim.platform.defense;

int main(string[] args) {
    if (runCli(args, (iterations) => new Pbkdf2PasswordHasher(iterations)))
        return 0;

    auto config = loadConfig();
    if (auto found = problems(config)) {
        foreach (p; found) logError("Configuration: %s", p);
        return 1;
    }
    configureLogging(config.logLevel);

    auto container = buildContainer(config);
    bootstrapIdentities(container);
    seedDemoData(container);
    startHousekeeping(container.tokens, container.requestLimiter, container.loginLimiter);

    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.server.host];
    settings.port = config.server.port;
    settings.maxRequestSize = 1024 * 1024;
    settings.serverString = "uim-defense";
    if (config.server.ownTls) {
        settings.tlsContext = createTLSContext(TLSContextKind.server);
        settings.tlsContext.useCertificateChainFile(config.server.tlsCertificate);
        settings.tlsContext.usePrivateKeyFile(config.server.tlsKey);
    }
    configureWebSessions(settings, config.server.secure);

    listenHTTP(settings, buildRouter(container));

    immutable scheme = config.server.ownTls ? "https" : "http";
    logInfo("Defense & Security service %s", serviceVersion);
    logInfo("  listening : %s://%s:%s", scheme, config.server.host, config.server.port);
    logInfo("  config    : %s", config.configSource);
    logInfo("  storage   : %s", container.store.kind);
    logInfo("  auth      : %s (JWT)", container.tokens.mode);
    logInfo("  frontend  : %s", config.server.frontendPath);
    logInfo("  web UI    : %s://%s:%s/ui/", scheme, config.server.host, config.server.port);
    logInfo("  API docs  : /api/v1/openapi.json");
    return runApplication();
}
