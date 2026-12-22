/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.security.password;

import std.array : split;
import std.conv : to;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import std.string : representation;
import uim.platform.asset_strategy_performance.infrastructure.security.jwt : base64UrlDecode, base64UrlEncode, constantTimeEquals;
import uim.platform.asset_strategy_performance.infrastructure.security.random : secureRandom;
import uim.platform.asset_strategy_performance.ports.services : IPasswordHasher;

@safe:

/// PBKDF2-HMAC-SHA256 (RFC 8018) password hashing with a 16-byte random salt.
/// Encoded as "pbkdf2-sha256$<iterations>$<salt>$<hash>" (base64url); the iteration count can be raised
/// later without invalidating existing hashes.
class Pbkdf2PasswordHasher : IPasswordHasher {
    private uint iterations;

    this(uint iterations = 100_000) {
        this.iterations = iterations;
    }

    string hash(string password) {
        auto salt = secureRandom(16);
        auto dk = pbkdf2Sha256(password.representation, salt, iterations);
        return "pbkdf2-sha256$" ~ iterations.to!string ~ "$" ~ base64UrlEncode(salt) ~ "$" ~ base64UrlEncode(dk[]);
    }

    bool verify(string password, string encoded) {
        auto parts = encoded.split("$");
        if (parts.length != 4 || parts[0] != "pbkdf2-sha256") return false;
        try {
            auto rounds = parts[1].to!uint;
            if (rounds == 0 || rounds > 10_000_000) return false;
            auto salt = base64UrlDecode(parts[2]);
            auto expected = base64UrlDecode(parts[3]);
            auto dk = pbkdf2Sha256(password.representation, salt, rounds);
            return constantTimeEquals(dk[], expected);
        } catch (Exception) {
            return false;
        }
    }
}

/// PBKDF2 with HMAC-SHA256 and a 32-byte derived key (one block).
ubyte[32] pbkdf2Sha256(const(ubyte)[] password, const(ubyte)[] salt, uint iterations) {
    auto mac = HMAC!SHA256(password);
    mac.put(salt);
    mac.put(cast(ubyte[]) [0, 0, 0, 1]);
    ubyte[32] u = mac.finish();
    ubyte[32] t = u;
    foreach (_; 1 .. iterations) {
        mac.start();
        mac.put(u[]);
        u = mac.finish();
        t[] ^= u[];
    }
    return t;
}

unittest {
    import std.digest : toHexString, LetterCase;
    // RFC 7914 / common PBKDF2-HMAC-SHA256 test vectors
    assert(toHexString!(LetterCase.lower)(pbkdf2Sha256("password".representation, "salt".representation, 1))
        == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b");
    assert(toHexString!(LetterCase.lower)(pbkdf2Sha256("password".representation, "salt".representation, 2))
        == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43");

    auto hasher = new Pbkdf2PasswordHasher(1000);
    auto h = hasher.hash("Secret12345");
    assert(hasher.verify("Secret12345", h));
    assert(!hasher.verify("secret12345", h));
    assert(!hasher.verify("Secret12345", "garbage"));
}
