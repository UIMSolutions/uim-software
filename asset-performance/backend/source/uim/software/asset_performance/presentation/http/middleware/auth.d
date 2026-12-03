/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.presentation.http.middleware.auth;

import std.algorithm.searching : startsWith;
import std.string : strip;
import vibe.http.server;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;

@safe:

/// Resolves the request principal from the `Authorization: Bearer <JWT>` header.
class AuthMiddleware {
    private ITokenService tokens;
    private IAuthenticate auth;

    this(ITokenService tokens, IAuthenticate auth) {
        this.tokens = tokens;
        this.auth = auth;
    }

    /// Throws AuthenticationException (-> 401) when no valid token is present.
    Principal authenticate(scope HTTPServerRequest req) {
        auto header = req.headers.get("Authorization", "").strip;
        if (header.length < 8 || !(header.startsWith("Bearer ") || header.startsWith("bearer ")))
            throw new AuthenticationException("missingToken", "Bearer token missing");
        Principal p;
        string error;
        if (!tokens.verify(header[7 .. $], p, error)) throw new AuthenticationException(error, "Invalid token");
        return auth.principalOf(p);
    }
}
