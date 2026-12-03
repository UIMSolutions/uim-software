/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.configuration.config;

import std.algorithm.searching : canFind, startsWith;
import std.array : split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toLower;
import vibe.data.json;
import uim.software.asset_performance.infrastructure.serialization;

@safe:

struct HttpConfig {
    string host = "0.0.0.0";
    ushort port = 8105;
    bool serveFrontend = true;
    string frontendPath = "../frontend";
    string[] corsOrigins;
}

/// kind: memory | file | sqlite | postgres | mongodb
struct StorageConfig {
    string kind = "memory";
    string filePath = "data/store";
    string sqlitePath = "data/apm.sqlite";
    string postgresUrl;
    string mongoUrl = "mongodb://127.0.0.1:27017";
    string mongoDatabase = "uim_apm";
}

/// mode: local (own login + HS256 JWT) | xsuaa (RS256 tokens from XSUAA via approuter) | hybrid (both)
struct AuthConfig {
    string mode = "local";
    string jwtSecret;
    string issuer = "uim-apm";
    string audience = "uim-apm";
    int tokenTtlMinutes = 60;
    int pbkdf2Iterations = 100_000;
    string adminUser = "admin";
    string adminPassword;
    string defaultTenant = "default";
    string xsappname;
    string xsuaaVerificationKey;
    string xsuaaUrl;
}

struct AppConfig {
    string serviceName = "uim-asset-performance";
    string serviceVersion = "2.0.0";
    string logLevel = "info";
    bool seedOnStart;
    HttpConfig http;
    StorageConfig storage;
    AuthConfig auth;
    /// Human readable notes produced while loading (e.g. generated secrets).
    string[] warnings;

    bool localLogin() const { return auth.mode == "local" || auth.mode == "hybrid"; }
    bool xsuaaLogin() const { return auth.mode == "xsuaa" || auth.mode == "hybrid"; }
}

/// Precedence: compiled defaults -> config/default.json (embedded) -> runtime JSON file
/// (APM_CONFIG or config/default.json) -> environment variables -> VCAP_SERVICES.
AppConfig loadConfig(string[string] env = null, string runtimeFile = null) @trusted {
    if (env is null) env = environment.toAA();
    AppConfig c;
    applyJson(c, parseJsonString(import("default.json")));

    immutable file = runtimeFile.length ? runtimeFile : env.get("APM_CONFIG", "config/default.json");
    if (file.length && exists(file)) applyJson(c, parseJsonString(readText(file)));

    applyEnv(c, env);
    if (auto vcap = "VCAP_SERVICES" in env) applyVcap(c, parseJsonString(*vcap), env);
    finalize(c);
    return c;
}

void applyJson(ref AppConfig c, Json j) {
    if (j.type != Json.Type.object) return;
    string[] errs;
    if ("serviceName" in j) c.serviceName = j["serviceName"].get!string;
    if ("logLevel" in j) c.logLevel = j["logLevel"].get!string;
    if ("seedOnStart" in j) c.seedOnStart = j["seedOnStart"].get!bool;
    if ("http" in j) c.http = fromJson!HttpConfig(j["http"], c.http, errs);
    if ("storage" in j) c.storage = fromJson!StorageConfig(j["storage"], c.storage, errs);
    if ("auth" in j) c.auth = fromJson!AuthConfig(j["auth"], c.auth, errs);
    foreach (e; errs) c.warnings ~= "config: invalid value " ~ e;
}

void applyEnv(ref AppConfig c, string[string] env) {
    string get(string[] names...) {
        foreach (n; names) if (auto v = n in env) return *v;
        return null;
    }
    bool flag(string v) { v = v.toLower; return v == "true" || v == "1" || v == "yes"; }

    if (auto v = get("APM_HOST", "ASSET_PERFORMANCE_HOST")) c.http.host = v;
    if (auto v = get("APM_PORT", "ASSET_PERFORMANCE_PORT", "PORT")) c.http.port = v.to!ushort;
    if (auto v = get("APM_SERVE_FRONTEND")) c.http.serveFrontend = flag(v);
    if (auto v = get("APM_FRONTEND_PATH")) c.http.frontendPath = v;
    if (auto v = get("APM_CORS_ORIGINS")) c.http.corsOrigins = splitList(v);
    if (auto v = get("APM_STORAGE")) c.storage.kind = v.toLower;
    if (auto v = get("APM_STORAGE_PATH")) c.storage.filePath = v;
    if (auto v = get("APM_SQLITE_PATH")) c.storage.sqlitePath = v;
    if (auto v = get("APM_POSTGRES_URL", "DATABASE_URL")) c.storage.postgresUrl = v;
    if (auto v = get("APM_MONGO_URL", "MONGODB_URI")) c.storage.mongoUrl = v;
    if (auto v = get("APM_MONGO_DB")) c.storage.mongoDatabase = v;
    if (auto v = get("APM_AUTH_MODE")) c.auth.mode = v.toLower;
    if (auto v = get("APM_JWT_SECRET")) c.auth.jwtSecret = v;
    if (auto v = get("APM_JWT_ISSUER")) c.auth.issuer = v;
    if (auto v = get("APM_TOKEN_TTL_MINUTES")) c.auth.tokenTtlMinutes = v.to!int;
    if (auto v = get("APM_PBKDF2_ITERATIONS")) c.auth.pbkdf2Iterations = v.to!int;
    if (auto v = get("APM_ADMIN_USER")) c.auth.adminUser = v.toLower;
    if (auto v = get("APM_ADMIN_PASSWORD")) c.auth.adminPassword = v;
    if (auto v = get("APM_DEFAULT_TENANT")) c.auth.defaultTenant = v;
    if (auto v = get("APM_SEED_ON_START", "ASSET_PERFORMANCE_SEED_ON_START")) c.seedOnStart = flag(v);
    if (auto v = get("APM_LOG_LEVEL")) c.logLevel = v.toLower;
}

/// Reads bound Cloud Foundry services: xsuaa, MongoDB and PostgreSQL.
void applyVcap(ref AppConfig c, Json vcap, string[string] env) @trusted {
    if (vcap.type != Json.Type.object) return;
    foreach (string label, instances; vcap) {
        if (instances.type != Json.Type.array) continue;
        foreach (inst; instances) {
            auto cred = inst["credentials"];
            if (cred.type != Json.Type.object) continue;
            immutable l = label.toLower;
            if (l == "xsuaa") {
                c.auth.xsappname = str(cred, "xsappname");
                c.auth.xsuaaVerificationKey = str(cred, "verificationkey");
                c.auth.xsuaaUrl = str(cred, "url");
                if ("APM_AUTH_MODE" !in env) c.auth.mode = "xsuaa";
            } else if (l.canFind("mongo")) {
                auto uri = str(cred, "uri");
                if (uri.length) {
                    c.storage.mongoUrl = uri;
                    if ("APM_STORAGE" !in env) c.storage.kind = "mongodb";
                }
            } else if (l.canFind("postgres")) {
                auto uri = str(cred, "uri");
                if (!uri.length && str(cred, "hostname").length)
                    uri = "postgresql://" ~ str(cred, "username") ~ ":" ~ str(cred, "password") ~ "@"
                        ~ str(cred, "hostname") ~ ":" ~ str(cred, "port") ~ "/" ~ str(cred, "dbname");
                if (uri.length) {
                    c.storage.postgresUrl = uri;
                    if ("APM_STORAGE" !in env) c.storage.kind = "postgres";
                }
            }
        }
    }
}

private void finalize(ref AppConfig c) {
    if (!["local", "xsuaa", "hybrid"].canFind(c.auth.mode)) {
        c.warnings ~= "auth.mode '" ~ c.auth.mode ~ "' unknown, falling back to 'local'";
        c.auth.mode = "local";
    }
    if (!["memory", "file", "sqlite", "postgres", "mongodb"].canFind(c.storage.kind)) {
        c.warnings ~= "storage.kind '" ~ c.storage.kind ~ "' unknown, falling back to 'memory'";
        c.storage.kind = "memory";
    }
    if (c.xsuaaLogin && c.auth.xsuaaVerificationKey.length == 0)
        c.warnings ~= "auth.mode includes xsuaa but no XSUAA verification key is bound";
    if (c.auth.tokenTtlMinutes <= 0 || c.auth.tokenTtlMinutes > 24 * 60) c.auth.tokenTtlMinutes = 60;
    if (c.auth.pbkdf2Iterations < 1000) c.auth.pbkdf2Iterations = 1000;
}

private string str(Json j, string key) {
    auto v = key in j;
    if (v is null) return null;
    if (v.type == Json.Type.string) return v.get!string;
    if (v.type == Json.Type.int_) return v.get!long.to!string;
    return null;
}

private string[] splitList(string s) {
    string[] r;
    foreach (p; s.split(",")) if (p.strip.length) r ~= p.strip;
    return r;
}
