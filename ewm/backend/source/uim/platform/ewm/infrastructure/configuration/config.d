/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.configuration.config;

import std.array : split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toLower, indexOf;
import vibe.data.json : Json, parseJsonString;

@safe:

struct ServerConfig {
    string host = "0.0.0.0";
    ushort port = 8132;
    string frontendPath = "../frontend";
    string[] corsOrigins;
    string tlsCertificate;               /// PEM certificate chain; HTTPS when both files are set
    string tlsKey;                       /// PEM private key
    bool secureCookies;                  /// Secure cookies and HSTS behind a TLS-terminating proxy
    bool trustProxy;                     /// take the client address from X-Forwarded-For (only behind a proxy)

    bool tls() const { return tlsCertificate.length && tlsKey.length; }
    /// True if browsers reach the service over HTTPS.
    bool https() const { return tls || secureCookies; }
}

struct StorageConfig {
    string type = "memory";              /// memory | file | postgres | mongodb
    string path = "data/store";          /// file store directory
    string postgresUrl;                  /// postgres://user:pw@host:5432/db
    string mongoUrl = "mongodb://localhost:27017";
    string mongoDatabase = "ewm";
    bool cache = true;                   /// write-through cache for postgres / mongodb
}

struct AuthConfig {
    string mode = "local";               /// local (HS256, built-in IAM) | xsuaa (RS256, SAP BTP)
    string jwtSecret;                    /// HS256 secret; generated per process when empty
    string issuer = "uim-ewm";
    string audience = "uim-ewm";
    long tokenTtlMinutes = 60;
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    size_t minPasswordLength = 10;
    uint passwordIterations = 600_000;   /// PBKDF2-HMAC-SHA256; weaker hashes are renewed at sign-in
    long maxSessionHours = 12;           /// tokens cannot be refreshed longer than this after sign-in
    long loginAttemptsPerMinute = 20;    /// failed sign-ins per client address; 0 = unlimited
    long requestsPerMinute = 1200;       /// API requests per user or anonymous client address; 0 = unlimited
    string adminUsername = "admin";
    string adminPassword;                /// bootstrap admin; generated and logged once when empty
    string demoPassword;                 /// password of the demo users (clerk, supervisor, viewer); no demo users when empty
    string xsappname = "ewm";        /// XSUAA application name (scope prefix)
    string verificationKey;              /// XSUAA RS256 public key (PEM)
    string clientId;                     /// XSUAA client id (audience)
}

/// Warehouse process settings.
struct OperationsConfig {
    double overdeliveryTolerance = 10;   /// percent a goods receipt may exceed the expected quantity
    bool allowPartialGoodsIssue;         /// goods issue of partly picked outbound deliveries
    bool autoCreateTasks = true;         /// putaway tasks on goods receipt, picking tasks on picking start
}

struct AppConfig {
    ServerConfig server;
    StorageConfig storage;
    AuthConfig auth;
    OperationsConfig operations;
    string logLevel = "info";
    bool seedDemoData = true;
    string configSource = "defaults";

    /// Backwards compatible accessors.
    string host() const { return server.host; }
    ushort port() const { return server.port; }
}

/// Loads the configuration. Precedence (low → high):
/// built-in defaults → config/default.json (or EWM_CONFIG) → environment variables → VCAP_SERVICES.
AppConfig loadConfig(string[string] env = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;

    auto file = env.get("EWM_CONFIG", "config/default.json");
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
        c.server.tlsCertificate = str(*s, "tlsCertificate", c.server.tlsCertificate);
        c.server.tlsKey = str(*s, "tlsKey", c.server.tlsKey);
        c.server.secureCookies = flag(*s, "secureCookies", c.server.secureCookies);
        c.server.trustProxy = flag(*s, "trustProxy", c.server.trustProxy);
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
        c.auth.maxSessionHours = num(*a, "maxSessionHours", c.auth.maxSessionHours);
        c.auth.loginAttemptsPerMinute = num(*a, "loginAttemptsPerMinute", c.auth.loginAttemptsPerMinute);
        c.auth.requestsPerMinute = num(*a, "requestsPerMinute", c.auth.requestsPerMinute);
        c.auth.adminUsername = str(*a, "adminUsername", c.auth.adminUsername);
        c.auth.adminPassword = str(*a, "adminPassword", c.auth.adminPassword);
        c.auth.demoPassword = str(*a, "demoPassword", c.auth.demoPassword);
        c.auth.xsappname = str(*a, "xsappname", c.auth.xsappname);
        c.auth.verificationKey = str(*a, "verificationKey", c.auth.verificationKey);
    }
    if (auto o = "operations" in j) {
        c.operations.overdeliveryTolerance = real_(*o, "overdeliveryTolerance", c.operations.overdeliveryTolerance);
        c.operations.allowPartialGoodsIssue = flag(*o, "allowPartialGoodsIssue", c.operations.allowPartialGoodsIssue);
        c.operations.autoCreateTasks = flag(*o, "autoCreateTasks", c.operations.autoCreateTasks);
    }
    if (auto s = "seed" in j) c.seedDemoData = flag(*s, "demoData", c.seedDemoData);
}

private void applyEnv(ref AppConfig c, string[string] env) {
    string get(string[] names...) {
        foreach (n; names) if (auto v = n in env) if ((*v).length) return *v;
        return null;
    }
    if (auto v = get("EWM_HOST")) c.server.host = v;
    if (auto v = get("EWM_PORT", "PORT")) c.server.port = v.to!ushort;
    if (auto v = get("EWM_FRONTEND_PATH")) c.server.frontendPath = v;
    if (auto v = get("EWM_CORS_ORIGINS")) c.server.corsOrigins = list(v);
    if (auto v = get("EWM_TLS_CERT")) c.server.tlsCertificate = v;
    if (auto v = get("EWM_TLS_KEY")) c.server.tlsKey = v;
    if (auto v = get("EWM_SECURE_COOKIES")) c.server.secureCookies = truthy(v);
    if (auto v = get("EWM_TRUST_PROXY")) c.server.trustProxy = truthy(v);
    if (auto v = get("EWM_LOG_LEVEL")) c.logLevel = v;
    if (auto v = get("EWM_STORAGE")) c.storage.type = v.toLower;
    if (auto v = get("EWM_STORAGE_PATH")) c.storage.path = v;
    if (auto v = get("EWM_POSTGRES_URL", "DATABASE_URL")) c.storage.postgresUrl = v;
    if (auto v = get("EWM_MONGO_URL", "MONGODB_URI")) c.storage.mongoUrl = v;
    if (auto v = get("EWM_MONGO_DB")) c.storage.mongoDatabase = v;
    if (auto v = get("EWM_STORAGE_CACHE")) c.storage.cache = truthy(v);
    if (auto v = get("EWM_AUTH_MODE")) c.auth.mode = v.toLower;
    if (auto v = get("EWM_JWT_SECRET")) c.auth.jwtSecret = v;
    if (auto v = get("EWM_JWT_ISSUER")) c.auth.issuer = v;
    if (auto v = get("EWM_TOKEN_TTL_MINUTES")) c.auth.tokenTtlMinutes = v.to!long;
    if (auto v = get("EWM_PASSWORD_ITERATIONS")) c.auth.passwordIterations = v.to!uint;
    if (auto v = get("EWM_MAX_SESSION_HOURS")) c.auth.maxSessionHours = v.to!long;
    if (auto v = get("EWM_LOGIN_RATE_LIMIT")) c.auth.loginAttemptsPerMinute = v.to!long;
    if (auto v = get("EWM_API_RATE_LIMIT")) c.auth.requestsPerMinute = v.to!long;
    if (auto v = get("EWM_ADMIN_USER")) c.auth.adminUsername = v;
    if (auto v = get("EWM_ADMIN_PASSWORD")) c.auth.adminPassword = v;
    if (auto v = get("EWM_DEMO_PASSWORD")) c.auth.demoPassword = v;
    if (auto v = get("EWM_SEED_DEMO")) c.seedDemoData = truthy(v);
    if (auto v = get("EWM_OVERDELIVERY_TOLERANCE")) c.operations.overdeliveryTolerance = v.to!double;
    if (auto v = get("EWM_PARTIAL_GOODS_ISSUE")) c.operations.allowPartialGoodsIssue = truthy(v);
    if (auto v = get("EWM_AUTO_TASKS")) c.operations.autoCreateTasks = truthy(v);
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
    auto c = loadConfig(["EWM_CONFIG": "does-not-exist.json", "PORT": "9000", "EWM_STORAGE": "FILE", "EWM_OVERDELIVERY_TOLERANCE": "5", "EWM_PARTIAL_GOODS_ISSUE": "yes",
        "VCAP_SERVICES": `{"xsuaa":[{"credentials":{"xsappname":"ewm!t1","verificationkey":"KEY","clientid":"sb-ewm"}}],
                           "postgresql-db":[{"credentials":{"uri":"postgres://u:p@h:5432/d"}}]}`]);
    assert(c.server.port == 9000);
    assert(c.operations.overdeliveryTolerance == 5 && c.operations.allowPartialGoodsIssue);
    assert(c.operations.autoCreateTasks);
    assert(c.auth.mode == "xsuaa" && c.auth.xsappname == "ewm!t1");
    assert(c.auth.clientId == "sb-ewm" && !c.server.https && c.auth.loginAttemptsPerMinute == 20);
    assert(c.storage.type == "postgres");   // VCAP wins over env
    assert(c.storage.postgresUrl == "postgres://u:p@h:5432/d");
}
