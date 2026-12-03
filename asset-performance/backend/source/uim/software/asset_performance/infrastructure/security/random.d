/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.security.random;

import std.base64 : Base64URLNoPadding;
import std.digest : toHexString, LetterCase;
import std.stdio : File;

@safe:

/// Cryptographically secure random bytes from the kernel CSPRNG.
ubyte[] secureRandomBytes(size_t n) @trusted {
    auto buf = new ubyte[n];
    auto f = File("/dev/urandom", "rb");
    scope (exit) f.close();
    auto got = f.rawRead(buf);
    if (got.length != n) throw new Exception("CSPRNG returned too few bytes");
    return buf;
}

/// URL-safe random token, e.g. for generated secrets and passwords.
string randomToken(size_t bytes = 32) {
    return Base64URLNoPadding.encode(secureRandomBytes(bytes)).idup;
}

string randomHex(size_t bytes) {
    return toHexString!(LetterCase.lower)(secureRandomBytes(bytes)).idup;
}
