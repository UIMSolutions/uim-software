module uim.platform.cve.infrastructure.configuration.config;

import std.algorithm.searching : canFind, startsWith;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.traits : FieldNameTuple;
import vibe.data.json : Json, parseJsonString;

@safe:

struct ServerConfig {
    string host = "127.0.0.1";
    long port = 8180;
    string publicPath = "public";           /// static files of the web pages
    string frontendPath = "../frontend";    /// OpenUI5 app; optional
    bool trustProxy;        /// take the client address from X-Forwarded-For (only behind a reverse proxy)
    bool secureCookies;     /// force the Secure flag, e.g. when a proxy terminates TLS
    string tlsCert;         /// PEM files: serve HTTPS directly
    string tlsKey;
}

struct LogConfig { string level = "info"; }

struct StorageConfig {
    string type = "file";   /// memory | file | postgres | mongodb
    string path = "data/store";
    string postgresUrl;     /// postgresql://user:password@host:5432/database?sslmode=require
    string mongoUrl;        /// mongodb://user:password@host:27017/?authSource=admin
    string mongoDatabase = "cve";
}

struct AuthConfig {
    string mode = "local";  /// local (built-in user management) | xsuaa (SAP BTP)
    string jwtSecret;       /// at least 32 characters; random per start when empty
    string issuer = "uim-cve";
    string audience = "uim-cve";
    long accessTokenMinutes = 10;
    long sessionHours = 12;
    long maxFailedLogins = 5;
    long lockMinutes = 15;
    long minPasswordLength = 12;
    long passwordIterations = 600_000;
    string adminUsername = "admin";
    string adminPassword;   /// first start only; random and printed once when empty
    string xsappname = "cve";
    string clientId;
    string verificationKey;
}

struct LimitsConfig {
    long requestsPerMinute = 600;
    long loginsPerMinute = 10;
}

struct SeedConfig { bool demoData; }

struct AppConfig {
    ServerConfig server;
    LogConfig log;
    StorageConfig storage;
    AuthConfig auth;
    LimitsConfig limits;
    SeedConfig seed;
}

/// Precedence (low → high): defaults → config/default.json (or CVE_CONFIG) → environment → VCAP_SERVICES.
/// Every value has an environment variable: CVE_<SECTION>_<NAME>, e.g. CVE_SERVER_PORT, CVE_AUTH_JWTSECRET.
AppConfig loadConfig(string[string] env = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;
    auto file = env.get("CVE_CONFIG", "config/default.json");
    auto json = exists(file) ? parseJsonString(readText(file)) : Json.emptyObject;
    if (auto port = "PORT" in env) c.server.port = (*port).to!long;

    static foreach (section; FieldNameTuple!AppConfig) {{
        auto values = section in json;
        alias S = typeof(__traits(getMember, c, section));
        static foreach (name; FieldNameTuple!S) {{
            alias F = typeof(__traits(getMember, S.init, name));
            enum key = section ~ "." ~ name;
            string text;
            bool found;
            if (values !is null) if (auto v = name in *values) {
                text = v.type == Json.Type.string ? v.get!string : v.toString;
                found = !(key == "server.port" && "PORT" in env);
            }
            if (auto v = ("CVE_" ~ upper(section) ~ "_" ~ upper(name)) in env) {
                text = *v;
                found = true;
            }
            if (found)
                try __traits(getMember, __traits(getMember, c, section), name) = text.to!F;
                catch (Exception) throw new Exception("invalid configuration value for " ~ key);
        }}
    }}
    if (auto vcap = "VCAP_SERVICES" in env) applyVcap(c, parseJsonString(*vcap));
    validate(c);
    return c;
}

private string upper(string s) {
    import std.string : toUpper;
    return s.toUpper;
}

private void applyVcap(ref AppConfig c, Json vcap) {
    auto bindings = "xsuaa" in vcap;
    if (bindings is null || bindings.type != Json.Type.array || bindings.length == 0) return;
    auto credentials = (*bindings)[0]["credentials"];
    c.auth.mode = "xsuaa";
    c.auth.xsappname = credentials["xsappname"].get!string;
    c.auth.clientId = credentials["clientid"].get!string;
    c.auth.verificationKey = credentials["verificationkey"].get!string;
}

/// Refuses to start with settings that would silently weaken security.
private void validate(const ref AppConfig c) {
    void need(bool ok, string message) { if (!ok) throw new Exception(message); }
    need(c.server.port > 0 && c.server.port < 65_536, "server.port is out of range");
    need(["memory", "file", "postgres", "mongodb"].canFind(c.storage.type),
        "CVE_STORAGE_TYPE must be memory, file, postgres or mongodb");
    need(c.storage.type != "postgres" || c.storage.postgresUrl.startsWith("postgres://", "postgresql://") > 0,
        "CVE_STORAGE_POSTGRESURL must be a postgresql:// URL");
    need(c.storage.type != "mongodb" || (c.storage.mongoUrl.startsWith("mongodb://") && c.storage.mongoDatabase.length),
        "CVE_STORAGE_MONGOURL must be a mongodb:// URL, and CVE_STORAGE_MONGODATABASE must be set");
    need(c.auth.mode == "local" || c.auth.mode == "xsuaa", "auth.mode must be local or xsuaa");
    need(c.auth.mode == "local" || c.auth.verificationKey.length > 0, "auth.verificationKey is required for xsuaa");
    need(!c.auth.jwtSecret.length || c.auth.jwtSecret.length >= 32, "auth.jwtSecret needs at least 32 characters");
    need(c.auth.passwordIterations >= 100_000, "auth.passwordIterations must be at least 100000");
    need(c.auth.minPasswordLength >= 8, "auth.minPasswordLength must be at least 8");
    need(c.auth.accessTokenMinutes > 0 && c.auth.sessionHours > 0 && c.auth.maxFailedLogins > 0
        && c.auth.lockMinutes > 0 && c.limits.requestsPerMinute > 0 && c.limits.loginsPerMinute > 0,
        "durations and limits must be positive");
    need((c.server.tlsCert.length > 0) == (c.server.tlsKey.length > 0), "tlsCert and tlsKey belong together");
}

unittest {
    auto c = loadConfig(["CVE_CONFIG": "none.json", "PORT": "9000", "CVE_STORAGE_TYPE": "memory",
        "CVE_SERVER_TRUSTPROXY": "true"]);
    assert(c.server.port == 9000 && c.storage.type == "memory" && c.server.trustProxy);
    bool rejected;
    try loadConfig(["CVE_CONFIG": "none.json", "CVE_AUTH_JWTSECRET": "short"]); catch (Exception) rejected = true;
    assert(rejected);
    foreach (type; ["oracle", "postgres", "mongodb"]) {
        rejected = false;
        try loadConfig(["CVE_CONFIG": "none.json", "CVE_STORAGE_TYPE": type]); catch (Exception) rejected = true;
        assert(rejected, type);
    }
    assert(loadConfig(["CVE_CONFIG": "none.json", "CVE_STORAGE_TYPE": "postgres",
        "CVE_STORAGE_POSTGRESURL": "postgresql://db/cve"]).storage.type == "postgres");
    auto x = loadConfig(["CVE_CONFIG": "none.json", "VCAP_SERVICES":
        `{"xsuaa":[{"credentials":{"xsappname":"cve!t1","clientid":"sb-cve","verificationkey":"KEY"}}]}`]);
    assert(x.auth.mode == "xsuaa" && x.auth.xsappname == "cve!t1");
}
