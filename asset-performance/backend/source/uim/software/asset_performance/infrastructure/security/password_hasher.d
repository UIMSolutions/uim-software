/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.security.password_hasher;

import std.array : split;
import std.base64 : Base64;
import std.conv : to;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.infrastructure.security.jwt : Jwt;
import uim.software.asset_performance.infrastructure.security.random;

@safe:

/// PBKDF2-HMAC-SHA256 (RFC 8018). Encoded as `pbkdf2-sha256$<iterations>$<salt>$<hash>`.
class Pbkdf2PasswordHasher : IPasswordHasher {
    private int iterations;

    this(int iterations = 100_000) {
        this.iterations = iterations;
    }

    string hash(string password) {
        auto salt = secureRandomBytes(16);
        auto dk = derive(cast(const(ubyte)[]) password, salt, iterations);
        return "pbkdf2-sha256$" ~ iterations.to!string ~ "$" ~ Base64.encode(salt).idup ~ "$" ~ Base64.encode(dk[]).idup;
    }

    bool verify(string password, string encoded) {
        auto parts = encoded.split("$");
        if (parts.length != 4 || parts[0] != "pbkdf2-sha256") return false;
        try {
            immutable iter = parts[1].to!int;
            if (iter < 1 || iter > 10_000_000) return false;
            auto salt = Base64.decode(parts[2]);
            auto expected = Base64.decode(parts[3]);
            auto dk = derive(cast(const(ubyte)[]) password, salt, iter);
            return Jwt.constantTimeEquals(dk[], expected);
        } catch (Exception) {
            return false;
        }
    }

    /// Single-block PBKDF2 (dkLen = 32 = hLen).
    static ubyte[32] derive(const(ubyte)[] password, const(ubyte)[] salt, int iterations) {
        auto u = Jwt.hmacSha256(password, salt ~ cast(ubyte[])[0, 0, 0, 1]);
        ubyte[32] t = u;
        foreach (_; 1 .. iterations) {
            u = Jwt.hmacSha256(password, u[]);
            foreach (i; 0 .. 32) t[i] ^= u[i];
        }
        return t;
    }
}
