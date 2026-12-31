/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.cve.infrastructure.security.password;

import std.array : split;
import std.conv : to;
import std.string : representation;
import vibe.core.concurrency : performInWorker;
import vibe.core.task : Task;
import uim.platform.cve.infrastructure.security.jwt : base64UrlDecode, base64UrlEncode, constantTimeEquals;
import uim.platform.cve.infrastructure.security.random : secureRandom;
import uim.platform.cve.ports.services : IPasswordHasher;

@safe:

/// PBKDF2-HMAC-SHA256 (RFC 8018) with a 16-byte random salt, encoded as
/// "pbkdf2-sha256$<iterations>$<salt>$<hash>" (base64url).
/// The computation is slow by design, so it runs in a worker thread and never blocks other requests.
class Pbkdf2PasswordHasher : IPasswordHasher {
    private uint iterations;

    this(uint iterations = 600_000) {
        this.iterations = iterations;
    }

    string hash(string password) {
        auto salt = secureRandom(16).idup;
        return "pbkdf2-sha256$" ~ iterations.to!string ~ "$" ~ base64UrlEncode(salt) ~ "$"
            ~ base64UrlEncode(derive(password, salt, iterations));
    }

    bool verify(string password, string encoded) {
        auto parts = encoded.split("$");
        if (parts.length != 4 || parts[0] != "pbkdf2-sha256") return false;
        try {
            immutable rounds = parts[1].to!uint;
            if (rounds == 0 || rounds > 10_000_000) return false;
            auto actual = derive(password, base64UrlDecode(parts[2]).idup, rounds);
            return constantTimeEquals(actual, base64UrlDecode(parts[3]));
        } catch (Exception) {
            return false;
        }
    }

    bool outdated(string encoded) {
        auto parts = encoded.split("$");
        return parts.length != 4 || parts[1] != iterations.to!string;
    }

    private static immutable(ubyte)[] derive(string password, immutable(ubyte)[] salt, uint rounds) @trusted {
        auto key = Task.getThis() == Task.init
            ? pbkdf2Sha256(password, salt, rounds)
            : performInWorker(&pbkdf2Sha256, password, salt, rounds);
        if (!key.length) throw new Exception("PBKDF2 failed");
        return key;
    }
}

private extern (C) nothrow @nogc @system {
    struct EVP_MD;
    const(EVP_MD)* EVP_sha256();
    int PKCS5_PBKDF2_HMAC(const(char)* pass, int passlen, const(ubyte)* salt, int saltlen, int iter,
        const(EVP_MD)* digest, int keylen, ubyte* out_);
}

/// 32-byte key; empty when OpenSSL reports an error.
immutable(ubyte)[] pbkdf2Sha256(string password, immutable(ubyte)[] salt, uint iterations) @trusted nothrow {
    auto key = new ubyte[32];
    if (PKCS5_PBKDF2_HMAC(password.ptr, cast(int) password.length, salt.ptr, cast(int) salt.length,
            cast(int) iterations, EVP_sha256(), cast(int) key.length, key.ptr) != 1)
        return null;
    return cast(immutable) key;
}

unittest {
    import std.digest : toHexString, LetterCase;
    // Common PBKDF2-HMAC-SHA256 test vectors
    assert(toHexString!(LetterCase.lower)(pbkdf2Sha256("password", "salt".representation, 1))
        == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b");
    assert(toHexString!(LetterCase.lower)(pbkdf2Sha256("password", "salt".representation, 2))
        == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43");

    auto hasher = new Pbkdf2PasswordHasher(1000);
    auto h = hasher.hash("Secret12345");
    assert(hasher.verify("Secret12345", h) && !hasher.outdated(h));
    assert(!hasher.verify("secret12345", h));
    assert(!hasher.verify("Secret12345", "garbage"));
    assert(new Pbkdf2PasswordHasher(2000).outdated(h));
}
