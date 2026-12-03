/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.cli;

import std.array : split;
import std.getopt;
import std.stdio : writeln;

@safe:

/// Command-line options (administrative commands and overrides).
struct CliOptions {
    bool help;
    bool showVersion;
    bool printConfig;
    bool printOpenApi;
    bool seed;
    string configFile;
    string storage;
    ushort port;
    string createUser;
    string password;
    string roles = "APM.Display";
    string tenant;
    string[] helpLines;
}

CliOptions parseCli(string[] args) @trusted {
    CliOptions o;
    auto r = getopt(args,
        std.getopt.config.passThrough,
        "version", "Print version and exit", &o.showVersion,
        "config", "JSON config file (default: config/default.json)", &o.configFile,
        "storage", "Storage: memory|file|sqlite|postgres|mongodb", &o.storage,
        "port", "HTTP port", &o.port,
        "seed", "Insert demo data on start", &o.seed,
        "print-config", "Print effective configuration (secrets redacted) and exit", &o.printConfig,
        "openapi", "Print the OpenAPI document and exit", &o.printOpenApi,
        "create-user", "Create a local user and exit (with --password, --roles, --tenant)", &o.createUser,
        "password", "Password for --create-user", &o.password,
        "roles", "Comma separated roles for --create-user", &o.roles,
        "tenant", "Tenant for --create-user", &o.tenant);
    o.help = r.helpWanted;
    if (o.help) {
        defaultGetoptPrinter("UIM Asset Performance Management service\n\nUsage: uim-asset-performance-service [options]\n", r.options);
    }
    return o;
}

string[] roleList(string roles) {
    import std.string : strip;
    string[] r;
    foreach (p; roles.split(",")) if (p.strip.length) r ~= p.strip;
    return r;
}
