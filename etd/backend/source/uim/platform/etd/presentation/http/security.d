/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.presentation.http.security;

import std.algorithm.searching : canFind, startsWith;
import std.array : split;
import std.string : strip, toLower;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.etd.infrastructure.configuration.config : ServerConfig;

@safe:

enum string apiContentPolicy = "default-src 'none'; frame-ancestors 'self'";

/// OpenUI5 is loaded from its CDN and sets inline styles; scripts are never inline.
enum string frontendContentPolicy = "default-src 'self'; script-src 'self' https://sdk.openui5.org; "
    ~ "style-src 'self' 'unsafe-inline' https://sdk.openui5.org; font-src 'self' data: https://sdk.openui5.org; "
    ~ "img-src 'self' data: https://sdk.openui5.org; connect-src 'self' https://sdk.openui5.org; "
    ~ "object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'self'";

/// Security headers of every response (API and static files).
void applySecurityHeaders(const ref ServerConfig config, scope HTTPServerRequest req, scope HTTPServerResponse res,
        string contentPolicy) {
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["X-Frame-Options"] = "SAMEORIGIN";
    res.headers["Referrer-Policy"] = "same-origin";
    res.headers["Permissions-Policy"] = "camera=(), geolocation=(), microphone=()";
    res.headers["Content-Security-Policy"] = contentPolicy;
    immutable secure = req.tls || (config.trustProxy && req.headers.get("X-Forwarded-Proto", "").toLower == "https");
    if (secure)
        res.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains";
}

/// Address used as the rate limiting key of anonymous requests. X-Forwarded-For can be forged by the client,
/// so it only counts behind a trusted proxy, and then only its last entry (written by that proxy).
string clientKey(const ref ServerConfig config, scope HTTPServerRequest req) {
    string address;
    if (config.trustProxy) {
        auto hops = req.headers.get("X-Forwarded-For", "").split(",");
        if (hops.length) address = hops[$ - 1].strip;
    }
    if (!address.length) address = req.clientAddress.toAddressString;
    return networkOf(address);
}

/// IPv6 clients own a whole /64 network, so they are grouped by it; IPv4 addresses are kept.
string networkOf(string address) @trusted {
    import std.digest : toHexString;
    import std.socket : Internet6Address, SocketException;
    import std.string : indexOf;

    if (address.indexOf(':') < 0) return address;
    if (address.toLower.startsWith("::ffff:")) return address[7 .. $];
    try {
        auto bytes = new Internet6Address(address, 0).addr;
        return toHexString(bytes[0 .. 8]).idup ~ "/64";
    } catch (SocketException) {
        return address;
    }
}

/// Development files next to the frontend that must not be served.
bool isPrivateFile(string path) {
    auto segments = path.toLower.split("/");
    foreach (s; segments)
        if (s.startsWith(".") || s == "node_modules") return true;
    static immutable files = ["package.json", "package-lock.json", "ui5.yaml"];
    return segments.length > 0 && files.canFind(segments[$ - 1]);
}

unittest {
    assert(networkOf("198.51.100.7") == "198.51.100.7");
    assert(networkOf("::ffff:198.51.100.7") == "198.51.100.7");
    assert(networkOf("2001:db8:1:2::1") == networkOf("2001:db8:1:2:ffff::9"));
    assert(networkOf("2001:db8:1:2::1") != networkOf("2001:db8:1:3::1"));
    assert(isPrivateFile("/package.json") && isPrivateFile("/node_modules/a/b.js") && isPrivateFile("/.git/config"));
    assert(!isPrivateFile("/index.html") && !isPrivateFile("/i18n/i18n_ja.properties"));
}
