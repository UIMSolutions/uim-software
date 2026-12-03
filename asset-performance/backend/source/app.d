/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module app;

import std.stdio : writeln, writefln, stderr;
import vibe.core.core : runApplication;
import vibe.core.log;
import vibe.data.json : Json;
import vibe.http.server;
import uim.software.asset_performance;

int main(string[] args) {
    auto cli = parseCli(args);
    if (cli.help) return 0;
    if (cli.showVersion) { writeln(AppConfig.init.serviceVersion); return 0; }
    if (cli.printOpenApi) { writeln(buildOpenApi(AppConfig.init.serviceVersion).toPrettyString); return 0; }

    AppConfig config;
    try {
        config = loadConfig(null, cli.configFile);
    } catch (Exception e) {
        stderr.writeln("Invalid configuration: ", e.msg);
        return 2;
    }
    if (cli.storage.length) config.storage.kind = cli.storage;
    if (cli.port) config.http.port = cli.port;
    if (cli.seed) config.seedOnStart = true;
    configureLogging(config.logLevel);

    Container c;
    try {
        c = new Container(config);
    } catch (Exception e) {
        stderr.writeln("Start-up failed (storage '", config.storage.kind, "'): ", e.msg);
        return 3;
    }

    if (cli.printConfig) { writeln(redacted(c.config).toPrettyString); return 0; }
    if (cli.createUser.length) return createUser(c, cli);

    foreach (w; c.config.warnings) logWarn("%s", w);
    if (auto pw = c.bootstrapAdmin())
        logWarn("Initial administrator '%s' created with generated password: %s  (change it after first logon)",
            c.config.auth.adminUser, pw);
    if (c.config.seedOnStart) {
        auto r = c.seeder.seed(c.systemPrincipal);
        logInfo("Demo data: inserted=%d skipped=%d (demo users: demo.viewer / demo.editor, password %s)",
            r.inserted, r.skipped, SeedDemoUseCase.demoPassword);
    }

    auto settings = new HTTPServerSettings;
    settings.port = c.config.http.port;
    settings.bindAddresses = [c.config.http.host];
    settings.maxRequestSize = 1024 * 1024;
    settings.serverString = "uim-apm";
    configureWebSessions(settings);
    auto listener = listenHTTP(settings, pipeline(c.router(), c.metrics, c.config.http.corsOrigins));
    scope (exit) listener.stopListening();

    logInfo("UIM Asset Performance %s listening on http://%s:%d (auth=%s, storage=%s)", c.config.serviceVersion,
        c.config.http.host, c.config.http.port, c.config.auth.mode, c.storage.kind);
    logInfo("Web UI: http://localhost:%d/ui/", c.config.http.port);
    logInfo("Fiori app: http://localhost:%d/  -  API help: /api/v1/help  -  OpenAPI: /api/v1/openapi.json", c.config.http.port);
    string[] unrecognized; // our own options were parsed by parseCli
    return runApplication(&unrecognized);
}

int createUser(Container c, CliOptions cli) {
    import std.string : toLower;
    auto admin = c.systemPrincipal;
    if (cli.tenant.length) admin.tenant = cli.tenant;
    UserDto u;
    u.username = cli.createUser.toLower;
    u.displayName = cli.createUser;
    u.roles = roleList(cli.roles);
    try {
        auto created = c.users.create(admin, u, cli.password);
        writefln("Created user %s (%s) in tenant %s with roles %s", created.username, created.id, created.tenantId, created.roles);
        return 0;
    } catch (ValidationException e) {
        stderr.writeln("Invalid user: ", e.details);
    } catch (Exception e) {
        stderr.writeln("Failed: ", e.msg);
    }
    return 1;
}

Json redacted(AppConfig c) {
    if (c.auth.jwtSecret.length) c.auth.jwtSecret = "***";
    if (c.auth.adminPassword.length) c.auth.adminPassword = "***";
    if (c.auth.xsuaaVerificationKey.length) c.auth.xsuaaVerificationKey = "***";
    auto j = Json.emptyObject;
    j["serviceName"] = c.serviceName;
    j["logLevel"] = c.logLevel;
    j["seedOnStart"] = c.seedOnStart;
    j["http"] = toJson(c.http);
    j["storage"] = toJson(c.storage, c.storage.postgresUrl.length ? ["postgresUrl"] : null);
    j["auth"] = toJson(c.auth);
    return j;
}
