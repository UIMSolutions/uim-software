/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.presentation.http.security;

import std.array : split;
import std.string : strip;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.eam.infrastructure.configuration.config : ServerConfig;

@safe:

/// Security headers of every response (REST API, web UI, static files).
void applySecurityHeaders(HTTPServerResponse res, const ref ServerConfig cfg) {
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["X-Frame-Options"] = "SAMEORIGIN";
    res.headers["Referrer-Policy"] = "same-origin";
    res.headers["Permissions-Policy"] = "camera=(), geolocation=(), microphone=()";
    if (cfg.https)
        res.headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains";
}

/// Address of the client, for rate limits and the audit log. X-Forwarded-For is used only behind a trusted proxy,
/// and only its last entry: the one that proxy added; everything before it can be forged by the client.
string clientAddress(HTTPServerRequest req, const ref ServerConfig cfg) {
    if (cfg.trustProxy) {
        auto last = lastForwarded(req.headers.get("X-Forwarded-For", ""));
        if (last.length) return last;
    }
    return req.clientAddress.toAddressString();
}

private string lastForwarded(string header) pure {
    auto parts = header.split(",");
    auto last = parts.length ? parts[$ - 1].strip : "";
    return last.length <= 64 ? last : "";
}

unittest {
    assert(lastForwarded("6.6.6.6, 10.0.0.7") == "10.0.0.7" && lastForwarded("10.0.0.7") == "10.0.0.7");
    assert(lastForwarded("") == "" && lastForwarded("a, ") == "");
}
