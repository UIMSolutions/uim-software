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
import uim.platform.etd;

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
    } catch (EtdException e) {
        logError("Startup failed: %s", new MessageCatalogs().text("en", e.messageKey, e.args));
        return 1;
    } catch (Exception e) {
        logError("Startup failed: %s", e.msg);
        return 1;
    }
    auto config = container.config;
    startHousekeeping(container.tokens, container.limiter);

    auto settings = new HTTPServerSettings;
    settings.bindAddresses = [config.server.host];
    settings.port = config.server.port;
    settings.maxRequestSize = 1024 * 1024;
    settings.serverString = "uim-etd";

    if (config.server.tls) {
        settings.tlsContext = createTLSContext(TLSContextKind.server);
        settings.tlsContext.useCertificateChainFile(config.server.tlsCertificate);
        settings.tlsContext.usePrivateKeyFile(config.server.tlsKey);
    } else if (config.server.tlsCertificate.length || config.server.tlsKey.length) {
        logError("Startup failed: TLS needs both ETD_TLS_CERT and ETD_TLS_KEY");
        return 1;
    }

    listenHTTP(settings, buildRouter(container));

    logInfo("Enterprise Threat Detection service %s", serviceVersion);
    logInfo("  listening : %s://%s:%s", config.server.tls ? "https" : "http", config.server.host, config.server.port);
    logInfo("  config    : %s", config.configSource);
    logInfo("  storage   : %s", container.store.kind);
    logInfo("  auth      : %s (JWT)", container.tokens.mode);
    logInfo("  frontend  : %s", config.server.frontendPath);
    logInfo("  API docs  : /api/v1/openapi.json");
    return runApplication();
}
