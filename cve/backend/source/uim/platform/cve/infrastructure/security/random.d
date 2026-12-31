/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.cve.infrastructure.security.random;

import std.digest : toHexString, LetterCase;
import std.stdio : File;

@safe:

/// Cryptographically secure random bytes from the operating system.
ubyte[] secureRandom(size_t length) @trusted {
    auto buffer = new ubyte[length];
    auto f = File("/dev/urandom", "rb");
    scope (exit) f.close();
    auto got = f.rawRead(buffer);
    if (got.length != length)
        throw new Exception("cannot read enough entropy from /dev/urandom");
    return buffer;
}

string randomHex(size_t bytes) {
    return toHexString!(LetterCase.lower)(secureRandom(bytes)).idup;
}

/// Random password that satisfies the password policy (upper, lower, digit, length).
string randomPassword(size_t length = 16) {
    enum alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
    auto bytes = secureRandom(length);
    char[] pw;
    foreach (b; bytes) pw ~= alphabet[b % alphabet.length];
    pw[0] = 'A' + bytes[0] % 26;
    pw[1] = 'a' + bytes[1] % 26;
    pw[2] = '2' + bytes[2] % 8;
    return pw.idup;
}

unittest {
    assert(secureRandom(16).length == 16);
    assert(randomHex(8).length == 16);
    assert(randomPassword().length == 16);
}

import uim.platform.cve.ports.services : IRandom;

class SystemRandom : IRandom {
    string token() { return randomHex(32); }
    string password() { return randomPassword(20); }
}
