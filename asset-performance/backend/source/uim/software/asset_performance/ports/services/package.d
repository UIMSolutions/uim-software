/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.ports.services;

import uim.software.asset_performance.domain;

@safe:

/// Issues and verifies bearer tokens (JWT).
interface ITokenService {
    struct Issued {
        string token;
        long expiresAt;
    }

    Issued issue(in Principal principal);
    /// Returns false and sets `error` (a message key) when the token is invalid.
    bool verify(string token, out Principal principal, out string error);
}

/// One-way password hashing (PBKDF2).
interface IPasswordHasher {
    string hash(string password);
    bool verify(string password, string encoded);
}

/// Time source, injectable for tests.
interface IClock {
    long nowUnix();
    string nowIso();
    string today();
}

/// Random identifiers.
interface IIdGenerator {
    string next(string prefix);
}
