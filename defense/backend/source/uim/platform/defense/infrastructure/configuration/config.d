/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.configuration.config;

import std.array : split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toLower, indexOf;
import vibe.data.json : Json, parseJsonString;

@safe:

struct ServerConfig {
    string host = "127.0.0.1";           /// 0.0.0.0 = reachable from other computers
    ushort port = 8130;
    string frontendPath = "../frontend";
    string[] corsOrigins;
    string tlsCertificate;               /// PEM certificate chain; together with tlsKey the server speaks HTTPS itself
    string tlsKey;                       /// PEM private key
    bool https;                          /// clients connect with HTTPS (own TLS or a proxy): secure cookies and HSTS
    bool trustProxy;                     /// take the client address from X-Forwarded-For (only behind a proxy)
    long requestsPerMinute = 600;        /// per user, or per address without a token; 0 = unlimited
    long loginsPerMinute = 20;           /// sign-in and password attempts per address; 0 = unlimited

    bool ownTls() const { return tlsCertificate.length && tlsKey.length; }
    bool secure() const { return https || ownTls; }
}

struct StorageConfig {
    string type = "memory";              /// memory | file | postgres | mongodb
    string path = "data/store";          /// file store directory
    string postgresUrl;                  /// postgres://user:pw@host:5432/db
    string mongoUrl = "mongodb://localhost:27017";
    string mongoDatabase = "defense";
    bool cache = true;                   /// write-through cache for postgres / mongodb
}

struct AuthConfig {
    string mode = "local";               /// local (HS256, built-in IAM) | xsuaa (RS256, SAP BTP)
    string jwtSecret;                    /// HS256 secret; generated per process when empty
    string issuer = "uim-defense";
    string audience = "uim-defense";
    long tokenTtlMinutes = 60;
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    size_t minPasswordLength = 10;
    uint passwordIterations = 100_000;
    string adminUsername = "admin";
    string adminPassword;                /// bootstrap admin; generated and logged once when empty
    string demoPassword;                 /// password of the demo users (planner, approver, viewer); no demo users when empty
    string xsappname = "defense";        /// XSUAA application name (scope prefix)
    string verificationKey;              /// XSUAA RS256 public key (PEM)
    string clientId;                     /// XSUAA client id (audience)
}

struct AppConfig {
    ServerConfig server;
    StorageConfig storage;
    AuthConfig auth;
    string logLevel = "info";
    bool seedDemoData = true;
    string configSource = "defaults";

    /// Backwards compatible accessors.
    string host() const { return server.host; }
    ushort port() const { return server.port; }
}

/// Loads the configuration. Precedence (low → high):
/// built-in defaults → config/default.json (or DEFENSE_CONFIG) → environment variables → VCAP_SERVICES.
AppConfig loadConfig(string[string] env = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;

    auto file = env.get("DEFENSE_CONFIG", "config/default.json");
    if (exists(file)) {
        applyFile(c, parseJsonString(readText(file)));
        c.configSource = file;
    }
    applyEnv(c, env);
    if (auto vcap = "VCAP_SERVICES" in env)
        applyVcap(c, parseJsonString(*vcap));
    c.storage.type = storageType(c.storage.type);
    return c;
}

private void applyFile(ref AppConfig c, Json j) {
    if (auto s = "server" in j) {
        c.server.host = str(*s, "host", c.server.host);
        c.server.port = cast(ushort) num(*s, "port", c.server.port);
        c.server.frontendPath = str(*s, "frontendPath", c.server.frontendPath);
        c.server.tlsCertificate = str(*s, "tlsCertificate", c.server.tlsCertificate);
        c.server.tlsKey = str(*s, "tlsKey", c.server.tlsKey);
        c.server.https = flag(*s, "https", c.server.https);
        c.server.trustProxy = flag(*s, "trustProxy", c.server.trustProxy);
        c.server.requestsPerMinute = num(*s, "requestsPerMinute", c.server.requestsPerMinute);
        c.server.loginsPerMinute = num(*s, "loginsPerMinute", c.server.loginsPerMinute);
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
    if (auto s = "seed" in j) c.seedDemoData = flag(*s, "demoData", c.seedDemoData);
}

private void applyEnv(ref AppConfig c, string[string] env) {
    string get(string[] names...) {
        foreach (n; names) if (auto v = n in env) if ((*v).length) return *v;
        return null;
    }
    if (auto v = get("DEFENSE_HOST", "defense_HOST")) c.server.host = v;
    if (auto v = get("DEFENSE_PORT", "defense_PORT", "PORT")) c.server.port = number!ushort("DEFENSE_PORT", v);
    if (auto v = get("DEFENSE_FRONTEND_PATH")) c.server.frontendPath = v;
    if (auto v = get("DEFENSE_CORS_ORIGINS")) c.server.corsOrigins = list(v);
    if (auto v = get("DEFENSE_TLS_CERT")) c.server.tlsCertificate = v;
    if (auto v = get("DEFENSE_TLS_KEY")) c.server.tlsKey = v;
    if (auto v = get("DEFENSE_HTTPS")) c.server.https = truthy(v);
    if (auto v = get("DEFENSE_TRUST_PROXY")) c.server.trustProxy = truthy(v);
    if (auto v = get("DEFENSE_RATE_LIMIT")) c.server.requestsPerMinute = number!long("DEFENSE_RATE_LIMIT", v);
    if (auto v = get("DEFENSE_LOGIN_RATE_LIMIT")) c.server.loginsPerMinute = number!long("DEFENSE_LOGIN_RATE_LIMIT", v);
    if (auto v = get("DEFENSE_LOG_LEVEL")) c.logLevel = v;
    if (auto v = get("DEFENSE_STORAGE")) c.storage.type = v.toLower;
    if (auto v = get("DEFENSE_STORAGE_PATH")) c.storage.path = v;
    if (auto v = get("DEFENSE_POSTGRES_URL", "DATABASE_URL")) c.storage.postgresUrl = v;
    if (auto v = get("DEFENSE_MONGO_URL", "MONGODB_URI")) c.storage.mongoUrl = v;
    if (auto v = get("DEFENSE_MONGO_DB")) c.storage.mongoDatabase = v;
    if (auto v = get("DEFENSE_STORAGE_CACHE")) c.storage.cache = truthy(v);
    if (auto v = get("DEFENSE_AUTH_MODE")) c.auth.mode = v.toLower;
    if (auto v = get("DEFENSE_JWT_SECRET")) c.auth.jwtSecret = v;
    if (auto v = get("DEFENSE_JWT_ISSUER")) c.auth.issuer = v;
    if (auto v = get("DEFENSE_TOKEN_TTL_MINUTES")) c.auth.tokenTtlMinutes = number!long("DEFENSE_TOKEN_TTL_MINUTES", v);
    if (auto v = get("DEFENSE_PASSWORD_ITERATIONS")) c.auth.passwordIterations = number!uint("DEFENSE_PASSWORD_ITERATIONS", v);
    if (auto v = get("DEFENSE_ADMIN_USER")) c.auth.adminUsername = v;
    if (auto v = get("DEFENSE_ADMIN_PASSWORD")) c.auth.adminPassword = v;
    if (auto v = get("DEFENSE_DEMO_PASSWORD")) c.auth.demoPassword = v;
    if (auto v = get("DEFENSE_SEED_DEMO")) c.seedDemoData = truthy(v);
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

private T number(T)(string name, string value) {
    try return value.strip.to!T;
    catch (Exception) throw new Exception(name ~ "='" ~ value ~ "' is not a valid number");
}

/// Settings the service cannot start with. Every message names the variable to change.
string[] problems(const ref AppConfig c) {
    import std.algorithm.searching : canFind, startsWith;
    string[] result;
    if (c.server.port == 0) result ~= "DEFENSE_PORT must be between 1 and 65535";
    if (c.server.tlsCertificate.length != 0 && !c.server.tlsKey.length) result ~= "DEFENSE_TLS_KEY is missing (DEFENSE_TLS_CERT is set)";
    if (c.server.tlsKey.length != 0 && !c.server.tlsCertificate.length) result ~= "DEFENSE_TLS_CERT is missing (DEFENSE_TLS_KEY is set)";
    if (!["memory", "file", "postgres", "mongodb"].canFind(c.storage.type))
        result ~= "DEFENSE_STORAGE='" ~ c.storage.type ~ "' is unknown (memory, file, postgres, mongodb)";
    if (c.storage.type == "file" && !c.storage.path.length) result ~= "DEFENSE_STORAGE_PATH must not be empty";
    if (c.storage.type == "postgres" && !c.storage.postgresUrl.length)
        result ~= "DEFENSE_POSTGRES_URL is missing (postgres://user:password@host:5432/database)";
    if (c.storage.type == "mongodb" && !c.storage.mongoUrl.startsWith("mongodb://"))
        result ~= "DEFENSE_MONGO_URL must start with mongodb:// (mongodb+srv:// is not supported: list the hosts instead)";
    if (c.auth.mode != "local" && c.auth.mode != "xsuaa") result ~= "DEFENSE_AUTH_MODE='" ~ c.auth.mode ~ "' is unknown (local, xsuaa)";
    if (c.auth.tokenTtlMinutes < 1) result ~= "DEFENSE_TOKEN_TTL_MINUTES must be at least 1";
    if (c.auth.passwordIterations < 1000) result ~= "DEFENSE_PASSWORD_ITERATIONS must be at least 1000";
    return result;
}

/// Accepts the usual spellings of the storage types.
private string storageType(string value) {
    switch (value.strip.toLower) {
    case "postgresql", "database", "sql": return "postgres";
    case "mongo": return "mongodb";
    default: return value.strip.toLower;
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
    auto c = loadConfig(["DEFENSE_CONFIG": "does-not-exist.json", "PORT": "9000", "DEFENSE_STORAGE": "FILE",
        "VCAP_SERVICES": `{"xsuaa":[{"credentials":{"xsappname":"defense!t1","verificationkey":"KEY","clientid":"sb-defense"}}],
                           "postgresql-db":[{"credentials":{"uri":"postgres://u:p@h:5432/d"}}]}`]);
    assert(c.server.port == 9000);
    assert(c.auth.mode == "xsuaa" && c.auth.xsappname == "defense!t1");
    assert(c.storage.type == "postgres");   // VCAP wins over env
    assert(c.storage.postgresUrl == "postgres://u:p@h:5432/d");
    assert(!c.server.secure);
    assert(loadConfig(["DEFENSE_CONFIG": "-", "DEFENSE_TLS_CERT": "c.pem", "DEFENSE_TLS_KEY": "k.pem"]).server.secure);
    assert(loadConfig(["DEFENSE_CONFIG": "-", "DEFENSE_LOGIN_RATE_LIMIT": "3"]).server.loginsPerMinute == 3);

    auto ok = loadConfig(["DEFENSE_CONFIG": "-"]);
    assert(problems(ok).length == 0 && ok.server.host == "127.0.0.1");
    auto bad = loadConfig(["DEFENSE_CONFIG": "-", "DEFENSE_STORAGE": "SQL", "DEFENSE_TLS_CERT": "c.pem"]);
    assert(problems(bad).length == 2);   // no key, no URL
    try {
        loadConfig(["DEFENSE_CONFIG": "-", "DEFENSE_PORT": "80x"]);
        assert(false);
    } catch (Exception e) assert(e.msg == "DEFENSE_PORT='80x' is not a valid number");
}
