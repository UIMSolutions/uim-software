/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.cli;

import std.stdio : readln, stderr, writeln, writefln;
import std.string : strip;
import uim.platform.defense.infrastructure.configuration.config;
import uim.platform.defense.ports.services : IPasswordHasher;

@safe:

enum string serviceVersion = "1.0.0";

/// Administrative command line. Returns true if a command was handled (the server is not started).
/// `hasher` creates the password hasher for the configured number of iterations.
bool runCli(string[] args, IPasswordHasher function(uint iterations) @safe hasher) @trusted {
    if (args.length < 2) return false;
    switch (args[1]) {
    case "--help", "-h", "help":
        writeln("uim-defense-platform-service ", serviceVersion, "\n\n",
            "Usage: uim-defense-platform-service [command]\n\n",
            "  (no command)       start the HTTP server\n",
            "  --version          print the version\n",
            "  --check-config     print the effective configuration (secrets masked)\n",
            "  --hash-password    read a password from stdin and print its PBKDF2 hash\n",
            "  --help             this help\n\n",
            "Configuration: config/default.json < DEFENSE_* environment variables < VCAP_SERVICES.\n",
            "See README.md for all settings.");
        return true;
    case "--version":
        writeln(serviceVersion);
        return true;
    case "--check-config":
        auto c = loadConfig();
        writefln("source        : %s", c.configSource);
        writefln("listen        : %s:%s", c.server.host, c.server.port);
        writefln("tls           : %s", c.server.ownTls ? "own certificate" : c.server.https ? "terminated by proxy" : "off");
        writefln("rate limits   : %s requests/min, %s sign-ins/min", c.server.requestsPerMinute, c.server.loginsPerMinute);
        writefln("frontend      : %s", c.server.frontendPath);
        writefln("log level     : %s", c.logLevel);
        writefln("storage       : %s (cache=%s)", c.storage.type, c.storage.cache);
        writefln("file path     : %s", c.storage.path);
        writefln("postgres      : %s", mask(c.storage.postgresUrl));
        writefln("mongodb       : %s / %s", mask(c.storage.mongoUrl), c.storage.mongoDatabase);
        writefln("auth mode     : %s", c.auth.mode);
        writefln("jwt secret    : %s", c.auth.jwtSecret.length ? "configured" : "generated at start");
        writefln("token ttl     : %s min", c.auth.tokenTtlMinutes);
        writefln("xsappname     : %s", c.auth.xsappname);
        writefln("demo data     : %s", c.seedDemoData);
        foreach (p; problems(c)) stderr.writeln("PROBLEM: ", p);
        return true;
    case "--hash-password":
        auto pw = readln().strip;
        writeln(hasher(loadConfig().auth.passwordIterations).hash(pw));
        return true;
    default:
        stderr.writeln("Unknown command ", args[1], " (try --help)");
        return true;
    }
}

/// Hides the password of a connection URL.
string mask(string url) pure {
    import std.string : indexOf, lastIndexOf;
    auto at = url.lastIndexOf('@');
    auto scheme = url.indexOf("://");
    if (at < 0 || scheme < 0) return url;
    auto colon = url[scheme + 3 .. at].indexOf(':');
    if (colon < 0) return url;
    return url[0 .. scheme + 3 + colon + 1] ~ "****" ~ url[at .. $];
}

unittest {
    assert(mask("postgres://u:secret@h/db") == "postgres://u:****@h/db");
    assert(mask("mongodb://localhost:27017") == "mongodb://localhost:27017");
}
