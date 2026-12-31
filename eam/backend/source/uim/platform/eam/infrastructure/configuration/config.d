/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.configuration.config;

import std.array : split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toLower, indexOf;
import vibe.data.json : Json, parseJsonString;

@safe:

struct ServerConfig {
    string host = "0.0.0.0";
    ushort port = 8120;
    string frontendPath = "../frontend";
    string[] corsOrigins;
    bool https;                          /// reached through HTTPS (TLS ends at a proxy): HSTS and Secure cookies
    bool trustProxy;                     /// take the client address from X-Forwarded-For (only behind a proxy that sets it)
    long requestsPerMinute = 600;        /// API requests per user and minute; 0: no limit
}

struct StorageConfig {
    string type = "memory";              /// memory | file | postgres | mongodb
    string path = "data/store";          /// file store directory
    string postgresUrl;                  /// postgres://user:pw@host:5432/db
    string mongoUrl = "mongodb://localhost:27017";
    string mongoDatabase = "eam";
    bool cache = true;                   /// write-through cache for postgres / mongodb
}

struct AuthConfig {
    string mode = "local";               /// local (HS256, built-in IAM) | xsuaa (RS256, SAP BTP)
    string jwtSecret;                    /// HS256 secret; generated per process when empty
    string issuer = "uim-eam";
    string audience = "uim-eam";
    long tokenTtlMinutes = 60;
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    long loginAttemptsPerAddress = 30;   /// failed sign-ins per client address within lockMinutes; 0: no limit
    size_t minPasswordLength = 10;
    uint passwordIterations = 600_000;
    string adminUsername = "admin";
    string adminPassword;                /// bootstrap admin; generated and logged once when empty
    string demoPassword;                 /// password of the demo users (clerk, buyer, manager, viewer); no demo users when empty
    string xsappname = "eam";            /// XSUAA application name (scope prefix)
    string verificationKey;              /// XSUAA RS256 public key (PEM)
    string clientId;                     /// XSUAA client id (audience)
}

/// Maintenance process settings.
struct MaintenanceConfig {
    bool equipmentDownDuringRepair = true;      /// corrective work in progress sets the equipment "inMaintenance"
    bool completeNotificationWithOrder = true;  /// technical completion of an order completes its notification
    bool requireWorkCenterOnRelease = true;     /// orders need a work center to be released
    long warrantyWarningDays = 60;              /// warranty ending within this many days needs attention
}

/// Multi-tenancy settings.
struct TenancyConfig {
    string providerTenant = "default";          /// tenant of the platform administrators (XSUAA: provider zone id)
    string providerName = "Provider";           /// display name of the provider tenant
}

struct AppConfig {
    ServerConfig server;
    StorageConfig storage;
    AuthConfig auth;
    MaintenanceConfig maintenance;
    TenancyConfig tenancy;
    string logLevel = "info";
    bool seedDemoData = true;
    string configSource = "defaults";

    /// Backwards compatible accessors.
    string host() const { return server.host; }
    ushort port() const { return server.port; }
}

/// Loads the configuration. Precedence (low → high):
/// built-in defaults → config/default.json (or EAM_CONFIG) → environment variables → VCAP_SERVICES.
AppConfig loadConfig(string[string] env = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;

    auto file = env.get("EAM_CONFIG", "config/default.json");
    if (exists(file)) {
        applyFile(c, parseJsonString(readText(file)));
        c.configSource = file;
    }
    applyEnv(c, env);
    if (auto vcap = "VCAP_SERVICES" in env)
        applyVcap(c, parseJsonString(*vcap));
    return c;
}

private void applyFile(ref AppConfig c, Json j) {
    if (auto s = "server" in j) {
        c.server.host = str(*s, "host", c.server.host);
        c.server.port = cast(ushort) num(*s, "port", c.server.port);
        c.server.frontendPath = str(*s, "frontendPath", c.server.frontendPath);
        if (auto o = "corsOrigins" in *s) foreach (v; (*o).byValue) c.server.corsOrigins ~= v.get!string;
        c.server.https = flag(*s, "https", c.server.https);
        c.server.trustProxy = flag(*s, "trustProxy", c.server.trustProxy);
        c.server.requestsPerMinute = num(*s, "requestsPerMinute", c.server.requestsPerMinute);
    }
    if (auto l = "log" in j) c.logLevel = str(*l, "level", c.logLevel);
    if (auto s = "storage" in j) {
        c.storage.type = str(*s, "type", c.storage.type);
        c.storage.path = str(*s, "path", c.storage.path);
        c.storage.postgresUrl = str(*s, "postgresUrl", c.storage.postgresUrl);
        c.storage.mongoUrl = str(*s, "mongoUrl", c.storage.mongoUrl);
        c.storage.mongoDatabase = str(*s, "mongoDatabase", c.storage.mongoDatabase);
        c.storage.cache = flag(*s, "cache", c.storage.cache);
    }
    if (auto a = "auth" in j) {
        c.auth.mode = str(*a, "mode", c.auth.mode);
        c.auth.jwtSecret = str(*a, "jwtSecret", c.auth.jwtSecret);
        c.auth.issuer = str(*a, "issuer", c.auth.issuer);
        c.auth.audience = str(*a, "audience", c.auth.audience);
        c.auth.tokenTtlMinutes = num(*a, "tokenTtlMinutes", c.auth.tokenTtlMinutes);
        c.auth.maxFailedLogins = num(*a, "maxFailedLogins", c.auth.maxFailedLogins);
        c.auth.lockMinutes = num(*a, "lockMinutes", c.auth.lockMinutes);
        c.auth.loginAttemptsPerAddress = num(*a, "loginAttemptsPerAddress", c.auth.loginAttemptsPerAddress);
        c.auth.minPasswordLength = cast(size_t) num(*a, "minPasswordLength", c.auth.minPasswordLength);
        c.auth.passwordIterations = cast(uint) num(*a, "passwordIterations", c.auth.passwordIterations);
        c.auth.adminUsername = str(*a, "adminUsername", c.auth.adminUsername);
        c.auth.adminPassword = str(*a, "adminPassword", c.auth.adminPassword);
        c.auth.demoPassword = str(*a, "demoPassword", c.auth.demoPassword);
        c.auth.xsappname = str(*a, "xsappname", c.auth.xsappname);
        c.auth.verificationKey = str(*a, "verificationKey", c.auth.verificationKey);
    }
    if (auto o = "maintenance" in j) {
        c.maintenance.equipmentDownDuringRepair = flag(*o, "equipmentDownDuringRepair", c.maintenance.equipmentDownDuringRepair);
        c.maintenance.completeNotificationWithOrder = flag(*o, "completeNotificationWithOrder",
            c.maintenance.completeNotificationWithOrder);
        c.maintenance.requireWorkCenterOnRelease = flag(*o, "requireWorkCenterOnRelease", c.maintenance.requireWorkCenterOnRelease);
        c.maintenance.warrantyWarningDays = num(*o, "warrantyWarningDays", c.maintenance.warrantyWarningDays);
    }
    if (auto t = "tenancy" in j) {
        c.tenancy.providerTenant = str(*t, "providerTenant", c.tenancy.providerTenant);
        c.tenancy.providerName = str(*t, "providerName", c.tenancy.providerName);
    }
    if (auto s = "seed" in j) c.seedDemoData = flag(*s, "demoData", c.seedDemoData);
}

private void applyEnv(ref AppConfig c, string[string] env) {
    string get(string[] names...) {
        foreach (n; names) if (auto v = n in env) if ((*v).length) return *v;
        return null;
    }
    if (auto v = get("EAM_HOST")) c.server.host = v;
    if (auto v = get("EAM_PORT", "PORT")) c.server.port = v.to!ushort;
    if (auto v = get("EAM_FRONTEND_PATH")) c.server.frontendPath = v;
    if (auto v = get("EAM_CORS_ORIGINS")) c.server.corsOrigins = list(v);
    if (auto v = get("EAM_HTTPS")) c.server.https = truthy(v);
    if (auto v = get("EAM_TRUST_PROXY")) c.server.trustProxy = truthy(v);
    if (auto v = get("EAM_REQUESTS_PER_MINUTE")) c.server.requestsPerMinute = v.to!long;
    if (auto v = get("EAM_LOGIN_ATTEMPTS_PER_ADDRESS")) c.auth.loginAttemptsPerAddress = v.to!long;
    if (auto v = get("EAM_LOG_LEVEL")) c.logLevel = v;
    if (auto v = get("EAM_STORAGE")) c.storage.type = v.toLower;
    if (auto v = get("EAM_STORAGE_PATH")) c.storage.path = v;
    if (auto v = get("EAM_POSTGRES_URL", "DATABASE_URL")) c.storage.postgresUrl = v;
    if (auto v = get("EAM_MONGO_URL", "MONGODB_URI")) c.storage.mongoUrl = v;
    if (auto v = get("EAM_MONGO_DB")) c.storage.mongoDatabase = v;
    if (auto v = get("EAM_STORAGE_CACHE")) c.storage.cache = truthy(v);
    if (auto v = get("EAM_AUTH_MODE")) c.auth.mode = v.toLower;
    if (auto v = get("EAM_JWT_SECRET")) c.auth.jwtSecret = v;
    if (auto v = get("EAM_JWT_ISSUER")) c.auth.issuer = v;
    if (auto v = get("EAM_TOKEN_TTL_MINUTES")) c.auth.tokenTtlMinutes = v.to!long;
    if (auto v = get("EAM_PASSWORD_ITERATIONS")) c.auth.passwordIterations = v.to!uint;
    if (auto v = get("EAM_ADMIN_USER")) c.auth.adminUsername = v;
    if (auto v = get("EAM_ADMIN_PASSWORD")) c.auth.adminPassword = v;
    if (auto v = get("EAM_DEMO_PASSWORD")) c.auth.demoPassword = v;
    if (auto v = get("EAM_SEED_DEMO")) c.seedDemoData = truthy(v);
    if (auto v = get("EAM_EQUIPMENT_DOWN_DURING_REPAIR")) c.maintenance.equipmentDownDuringRepair = truthy(v);
    if (auto v = get("EAM_COMPLETE_NOTIFICATION_WITH_ORDER")) c.maintenance.completeNotificationWithOrder = truthy(v);
    if (auto v = get("EAM_REQUIRE_WORK_CENTER_ON_RELEASE")) c.maintenance.requireWorkCenterOnRelease = truthy(v);
    if (auto v = get("EAM_WARRANTY_WARNING_DAYS")) c.maintenance.warrantyWarningDays = v.to!long;
    if (auto v = get("EAM_PROVIDER_TENANT")) c.tenancy.providerTenant = v;
    if (auto v = get("EAM_PROVIDER_NAME")) c.tenancy.providerName = v;
}

/// SAP BTP bindings: xsuaa → JWT RS256, postgresql-db / mongodb → storage.
private void applyVcap(ref AppConfig c, Json vcap) {
    if (vcap.type != Json.Type.object) return;
    foreach (kv; vcap.byKeyValue) {
        auto label = kv.key;
        auto instances = kv.value;
        if (instances.type != Json.Type.array || instances.length == 0) continue;
        auto creds = instances[0]["credentials"];
        if (creds.type != Json.Type.object) continue;
        auto l = label.toLower;
        if (l == "xsuaa") {
            c.auth.mode = "xsuaa";
            c.auth.xsappname = str(creds, "xsappname", c.auth.xsappname);
            c.auth.verificationKey = str(creds, "verificationkey", c.auth.verificationKey);
            c.auth.clientId = str(creds, "clientid", c.auth.clientId);
            // the provider subaccount's zone administers the tenants (unless configured explicitly)
            if (c.tenancy.providerTenant == "default")
                c.tenancy.providerTenant = str(creds, "zoneid", str(creds, "identityzoneid", c.tenancy.providerTenant));
        } else if (l.indexOf("postgres") >= 0) {
            c.storage.type = "postgres";
            c.storage.postgresUrl = str(creds, "uri", c.storage.postgresUrl);
        } else if (l.indexOf("mongo") >= 0) {
            c.storage.type = "mongodb";
            c.storage.mongoUrl = str(creds, "uri", c.storage.mongoUrl);
            c.storage.mongoDatabase = str(creds, "database", c.storage.mongoDatabase);
        }
    }
}

private string str(Json j, string key, string fallback) {
    auto p = key in j;
    return p !is null && p.type == Json.Type.string ? p.get!string : fallback;
}

private long num(Json j, string key, long fallback) {
    auto p = key in j;
    if (p is null) return fallback;
    if (p.type == Json.Type.int_) return p.get!long;
    if (p.type == Json.Type.string) return p.get!string.to!long;
    return fallback;
}

private bool flag(Json j, string key, bool fallback) {
    auto p = key in j;
    if (p is null) return fallback;
    if (p.type == Json.Type.bool_) return p.get!bool;
    if (p.type == Json.Type.string) return truthy(p.get!string);
    return fallback;
}

private bool truthy(string v) {
    auto s = v.strip.toLower;
    return s == "1" || s == "true" || s == "yes" || s == "on";
}

private string[] list(string v) {
    string[] result;
    foreach (p; v.split(",")) if (p.strip.length) result ~= p.strip;
    return result;
}

unittest {
    auto c = loadConfig(["EAM_CONFIG": "does-not-exist.json", "PORT": "9000", "EAM_STORAGE": "FILE", "EAM_WARRANTY_WARNING_DAYS": "30",
        "EAM_COMPLETE_NOTIFICATION_WITH_ORDER": "no",
        "VCAP_SERVICES": `{"xsuaa":[{"credentials":{"xsappname":"eam!t1","verificationkey":"KEY","clientid":"sb-eam","zoneid":"zone-1"}}],
                           "postgresql-db":[{"credentials":{"uri":"postgres://u:p@h:5432/d"}}]}`]);
    assert(c.server.port == 9000);
    assert(c.maintenance.warrantyWarningDays == 30 && !c.maintenance.completeNotificationWithOrder);
    assert(c.maintenance.equipmentDownDuringRepair && c.maintenance.requireWorkCenterOnRelease);
    assert(c.tenancy.providerTenant == "zone-1");
    assert(c.auth.mode == "xsuaa" && c.auth.xsappname == "eam!t1");
    assert(c.storage.type == "postgres");   // VCAP wins over env
    assert(c.storage.postgresUrl == "postgres://u:p@h:5432/d");
}
