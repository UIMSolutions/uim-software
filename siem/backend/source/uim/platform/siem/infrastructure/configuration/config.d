/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.infrastructure.configuration.config;

import std.array : split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toLower, indexOf;
import vibe.data.json : Json, parseJsonString;

@safe:

struct ServerConfig {
    string host = "0.0.0.0";
    ushort port = 8150;
    string frontendPath = "../frontend";
    string[] corsOrigins;
}

struct StorageConfig {
    string type = "memory";              /// memory | file | postgres | mongodb
    string path = "data/store";          /// file store directory
    string postgresUrl;                  /// postgres://user:pw@host:5432/db
    string mongoUrl = "mongodb://localhost:27017";
    string mongoDatabase = "siem";
    bool cache = true;                   /// write-through cache for postgres / mongodb
}

struct AuthConfig {
    string mode = "local";               /// local (HS256, built-in IAM) | xsuaa (RS256, SAP BTP)
    string jwtSecret;                    /// HS256 secret; generated per process when empty
    string issuer = "uim-siem";
    string audience = "uim-siem";
    long tokenTtlMinutes = 60;
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    size_t minPasswordLength = 10;
    uint passwordIterations = 100_000;
    string adminUsername = "admin";
    string adminPassword;                /// bootstrap admin; generated and logged once when empty
    string demoPassword;                 /// password of the demo users (clerk, buyer, manager, viewer); no demo users when empty
    string xsappname = "siem";            /// XSUAA application name (scope prefix)
    string verificationKey;              /// XSUAA RS256 public key (PEM)
    string clientId;                     /// XSUAA client id (audience)
}

/// Procurement and inventory process settings.
struct ProcurementConfig {
    double overdeliveryTolerance = 10;       /// percent above the ordered quantity a goods receipt may deliver
    bool requireReleasedRequisition = true;  /// only released requisitions can be converted into purchase orders
    bool requireInfoRecord = false;          /// purchase orders need a valid info record to be released
    bool closeRequisitionWithOrder = true;   /// closing a purchase order closes its requisition
}

struct AppConfig {
    ServerConfig server;
    StorageConfig storage;
    AuthConfig auth;
    ProcurementConfig procurement;
    string logLevel = "info";
    bool seedDemoData = true;
    string configSource = "defaults";

    /// Backwards compatible accessors.
    string host() const { return server.host; }
    ushort port() const { return server.port; }
}

/// Loads the configuration. Precedence (low → high):
/// built-in defaults → config/default.json (or SIEM_CONFIG) → environment variables → VCAP_SERVICES.
AppConfig loadConfig(string[string] env = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;

    auto file = env.get("SIEM_CONFIG", "config/default.json");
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
        c.auth.minPasswordLength = cast(size_t) num(*a, "minPasswordLength", c.auth.minPasswordLength);
        c.auth.passwordIterations = cast(uint) num(*a, "passwordIterations", c.auth.passwordIterations);
        c.auth.adminUsername = str(*a, "adminUsername", c.auth.adminUsername);
        c.auth.adminPassword = str(*a, "adminPassword", c.auth.adminPassword);
        c.auth.demoPassword = str(*a, "demoPassword", c.auth.demoPassword);
        c.auth.xsappname = str(*a, "xsappname", c.auth.xsappname);
        c.auth.verificationKey = str(*a, "verificationKey", c.auth.verificationKey);
    }
    if (auto o = "procurement" in j) {
        c.procurement.overdeliveryTolerance = real_(*o, "overdeliveryTolerance", c.procurement.overdeliveryTolerance);
        c.procurement.requireReleasedRequisition = flag(*o, "requireReleasedRequisition",
            c.procurement.requireReleasedRequisition);
        c.procurement.requireInfoRecord = flag(*o, "requireInfoRecord", c.procurement.requireInfoRecord);
        c.procurement.closeRequisitionWithOrder = flag(*o, "closeRequisitionWithOrder",
            c.procurement.closeRequisitionWithOrder);
    }
    if (auto s = "seed" in j) c.seedDemoData = flag(*s, "demoData", c.seedDemoData);
}

private void applyEnv(ref AppConfig c, string[string] env) {
    string get(string[] names...) {
        foreach (n; names) if (auto v = n in env) if ((*v).length) return *v;
        return null;
    }
    if (auto v = get("SIEM_HOST")) c.server.host = v;
    if (auto v = get("SIEM_PORT", "PORT")) c.server.port = v.to!ushort;
    if (auto v = get("SIEM_FRONTEND_PATH")) c.server.frontendPath = v;
    if (auto v = get("SIEM_CORS_ORIGINS")) c.server.corsOrigins = list(v);
    if (auto v = get("SIEM_LOG_LEVEL")) c.logLevel = v;
    if (auto v = get("SIEM_STORAGE")) c.storage.type = v.toLower;
    if (auto v = get("SIEM_STORAGE_PATH")) c.storage.path = v;
    if (auto v = get("SIEM_POSTGRES_URL", "DATABASE_URL")) c.storage.postgresUrl = v;
    if (auto v = get("SIEM_MONGO_URL", "MONGODB_URI")) c.storage.mongoUrl = v;
    if (auto v = get("SIEM_MONGO_DB")) c.storage.mongoDatabase = v;
    if (auto v = get("SIEM_STORAGE_CACHE")) c.storage.cache = truthy(v);
    if (auto v = get("SIEM_AUTH_MODE")) c.auth.mode = v.toLower;
    if (auto v = get("SIEM_JWT_SECRET")) c.auth.jwtSecret = v;
    if (auto v = get("SIEM_JWT_ISSUER")) c.auth.issuer = v;
    if (auto v = get("SIEM_TOKEN_TTL_MINUTES")) c.auth.tokenTtlMinutes = v.to!long;
    if (auto v = get("SIEM_PASSWORD_ITERATIONS")) c.auth.passwordIterations = v.to!uint;
    if (auto v = get("SIEM_ADMIN_USER")) c.auth.adminUsername = v;
    if (auto v = get("SIEM_ADMIN_PASSWORD")) c.auth.adminPassword = v;
    if (auto v = get("SIEM_DEMO_PASSWORD")) c.auth.demoPassword = v;
    if (auto v = get("SIEM_SEED_DEMO")) c.seedDemoData = truthy(v);
    if (auto v = get("SIEM_OVERDELIVERY_TOLERANCE")) c.procurement.overdeliveryTolerance = v.to!double;
    if (auto v = get("SIEM_REQUIRE_RELEASED_REQUISITION")) c.procurement.requireReleasedRequisition = truthy(v);
    if (auto v = get("SIEM_REQUIRE_INFO_RECORD")) c.procurement.requireInfoRecord = truthy(v);
    if (auto v = get("SIEM_CLOSE_REQUISITION_WITH_ORDER")) c.procurement.closeRequisitionWithOrder = truthy(v);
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

private double real_(Json j, string key, double fallback) {
    auto p = key in j;
    if (p is null) return fallback;
    if (p.type == Json.Type.int_) return cast(double) p.get!long;
    if (p.type == Json.Type.float_) return p.get!double;
    if (p.type == Json.Type.string) return p.get!string.to!double;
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
    auto c = loadConfig(["SIEM_CONFIG": "does-not-exist.json", "PORT": "9000", "SIEM_STORAGE": "FILE", "SIEM_OVERDELIVERY_TOLERANCE": "5",
        "SIEM_REQUIRE_INFO_RECORD": "yes",
        "VCAP_SERVICES": `{"xsuaa":[{"credentials":{"xsappname":"siem!t1","verificationkey":"KEY","clientid":"sb-siem"}}],
                           "postgresql-db":[{"credentials":{"uri":"postgres://u:p@h:5432/d"}}]}`]);
    assert(c.server.port == 9000);
    assert(c.procurement.overdeliveryTolerance == 5 && c.procurement.requireInfoRecord);
    assert(c.procurement.requireReleasedRequisition && c.procurement.closeRequisitionWithOrder);
    assert(c.auth.mode == "xsuaa" && c.auth.xsappname == "siem!t1");
    assert(c.storage.type == "postgres");   // VCAP wins over env
    assert(c.storage.postgresUrl == "postgres://u:p@h:5432/d");
}
