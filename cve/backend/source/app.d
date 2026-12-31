module app;

import vibe.core.core : runApplication;
import vibe.core.log : LogLevel, logError, logInfo, logWarn, setLogLevel;
import vibe.http.server : HTTPServerSettings, listenHTTP;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import composition;
import seed;
import uim.platform.cve;

int main() {
    try {
        auto config = loadConfig();
        setLogLevel(config.log.level == "debug" ? LogLevel.debug_
            : config.log.level == "warn" ? LogLevel.warn : LogLevel.info);
        auto container = new Container(config);
        if (container.services.local) {
            auto password = container.users.bootstrap(config.auth.adminUsername, config.auth.adminPassword);
            if (password.length)
                logWarn("First start: sign in as '%s' with the password %s (shown once, to be changed at sign-in)",
                    config.auth.adminUsername, password);
        }
        if (config.seed.demoData) seedDemoData(container.services);

        auto settings = new HTTPServerSettings;
        settings.bindAddresses = [config.server.host];
        settings.port = cast(ushort) config.server.port;
        settings.maxRequestSize = 256 * 1024;
        settings.serverString = null;
        if (config.server.tlsCert.length) {
            settings.tlsContext = createTLSContext(TLSContextKind.server);
            settings.tlsContext.useCertificateChainFile(config.server.tlsCert);
            settings.tlsContext.usePrivateKeyFile(config.server.tlsKey);
        } else if (config.server.host != "127.0.0.1" && !config.server.trustProxy)
            logWarn("Serving plain HTTP on %s: set server.tlsCert and server.tlsKey, or use a TLS proxy", config.server.host);
        listenHTTP(settings, buildRouter(container.services));
        logInfo("CVE Manager: auth %s, storage %s", config.auth.mode, config.storage.type);
    } catch (Exception e) {
        logError("Startup failed: %s", e.msg);
        return 1;
    }
    return runApplication();
}
