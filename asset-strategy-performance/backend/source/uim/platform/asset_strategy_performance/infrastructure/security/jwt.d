/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.security.jwt;

import std.algorithm.searching : canFind;
import std.array : split;
import std.base64 : Base64URLNoPadding;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import std.string : indexOf, replace, strip, representation;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Minimal, strict JSON Web Token (RFC 7519) support: HS256 sign/verify and RS256 verify.
/// "alg":"none" and algorithm confusion are rejected: the expected algorithm is fixed by configuration.

class JwtException : Exception {
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(msg, file, line);
    }
}

string base64UrlEncode(const(ubyte)[] data) @trusted {
    return Base64URLNoPadding.encode(data).idup;
}

/// Decodes unpadded base64url. Input is validated first: std.base64 must never see malformed,
/// attacker-controlled data (a length of 4n+1 crashes its decoder).
ubyte[] base64UrlDecode(string data) @trusted {
    auto s = data.strip;
    if (s.length % 4 == 1)
        throw new JwtException("malformed base64url");
    foreach (ch; s) {
        if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '-' || ch == '_'))
            throw new JwtException("malformed base64url");
    }
    try return Base64URLNoPadding.decode(s);
    catch (Exception) throw new JwtException("malformed base64url");
}

ubyte[32] hs256(const(ubyte)[] key, const(ubyte)[] data) {
    auto mac = HMAC!SHA256(key);
    mac.put(data);
    return mac.finish();
}

/// Constant-time comparison.
bool constantTimeEquals(const(ubyte)[] a, const(ubyte)[] b) pure nothrow @nogc {
    if (a.length != b.length) return false;
    ubyte diff;
    foreach (i; 0 .. a.length) diff |= a[i] ^ b[i];
    return diff == 0;
}

/// Signs claims with HS256.
string signHS256(Json claims, string secret) {
    auto header = base64UrlEncode(`{"alg":"HS256","typ":"JWT"}`.representation);
    auto payload = base64UrlEncode(claims.toString.representation);
    auto input = header ~ "." ~ payload;
    auto sig = hs256(secret.representation, input.representation);
    return input ~ "." ~ base64UrlEncode(sig[]);
}

/// Decoded, signature-checked token parts.
struct DecodedJwt {
    Json header;
    Json claims;
}

/// Splits and decodes a token without checking the signature.
DecodedJwt decodeUnverified(string token, out string signingInput, out ubyte[] signature) {
    auto parts = token.split(".");
    if (parts.length != 3 || !parts[0].length || !parts[1].length || !parts[2].length)
        throw new JwtException("token must have three parts");
    DecodedJwt d;
    try {
        d.header = parseJsonString(cast(string) base64UrlDecode(parts[0]).idup);
        d.claims = parseJsonString(cast(string) base64UrlDecode(parts[1]).idup);
    } catch (JwtException e) throw e;
    catch (Exception) throw new JwtException("malformed token json");
    if (d.header.type != Json.Type.object || d.claims.type != Json.Type.object)
        throw new JwtException("malformed token");
    signingInput = parts[0] ~ "." ~ parts[1];
    signature = base64UrlDecode(parts[2]);
    return d;
}

/// Verifies an HS256 token signature (not the claims).
DecodedJwt verifyHS256(string token, string secret) {
    string input;
    ubyte[] sig;
    auto d = decodeUnverified(token, input, sig);
    if (algOf(d) != "HS256") throw new JwtException("unexpected algorithm");
    auto expected = hs256(secret.representation, input.representation);
    if (!constantTimeEquals(expected[], sig)) throw new JwtException("invalid signature");
    return d;
}

/// Verifies an RS256 token signature with a PEM public key (XSUAA "verificationkey").
DecodedJwt verifyRS256(string token, string publicKeyPem) {
    string input;
    ubyte[] sig;
    auto d = decodeUnverified(token, input, sig);
    if (algOf(d) != "RS256") throw new JwtException("unexpected algorithm");
    if (!rsaSha256Verify(normalizePem(publicKeyPem), input.representation, sig))
        throw new JwtException("invalid signature");
    return d;
}

/// Checks exp / nbf (with leeway), and optionally iss / aud.
void checkClaims(Json claims, long now, string issuer = null, string audience = null, long leeway = 30) {
    auto exp = "exp" in claims;
    if (exp is null || exp.type != Json.Type.int_) throw new JwtException("missing exp");
    if (now > exp.get!long + leeway) throw new JwtException("token expired");
    if (auto nbf = "nbf" in claims)
        if (nbf.type == Json.Type.int_ && now + leeway < nbf.get!long) throw new JwtException("token not yet valid");
    if (issuer.length) {
        auto iss = "iss" in claims;
        if (iss is null || iss.type != Json.Type.string || iss.get!string != issuer) throw new JwtException("wrong issuer");
    }
    if (audience.length) {
        auto aud = "aud" in claims;
        bool ok;
        if (aud !is null) {
            if (aud.type == Json.Type.string) ok = aud.get!string == audience;
            else if (aud.type == Json.Type.array) foreach (a; (*aud).byValue) if (a.type == Json.Type.string && a.get!string == audience) ok = true;
        }
        if (!ok) throw new JwtException("wrong audience");
    }
}

private string algOf(const ref DecodedJwt d) @trusted {
    auto alg = "alg" in d.header;
    return alg !is null && alg.type == Json.Type.string ? alg.get!string : "";
}

/// XSUAA delivers the key on one line; OpenSSL expects 64-character lines.
string normalizePem(string pem) {
    enum begin = "-----BEGIN PUBLIC KEY-----", end = "-----END PUBLIC KEY-----";
    auto body_ = pem.replace("\\n", "").replace("\n", "").replace("\r", "").replace(begin, "").replace(end, "").replace(" ", "");
    string result = begin ~ "\n";
    for (size_t i = 0; i < body_.length; i += 64)
        result ~= body_[i .. (i + 64 < body_.length ? i + 64 : body_.length)] ~ "\n";
    return result ~ end ~ "\n";
}

// --- OpenSSL (libcrypto) for RSA-SHA256 verification -------------------------------------------
private extern (C) nothrow @nogc @system {
    struct BIO;
    struct EVP_PKEY;
    struct EVP_MD_CTX;
    struct EVP_MD;
    struct ENGINE;
    BIO* BIO_new_mem_buf(const(void)* buf, int len);
    int BIO_free(BIO* a);
    EVP_PKEY* PEM_read_bio_PUBKEY(BIO* bp, EVP_PKEY** x, void* cb, void* u);
    void EVP_PKEY_free(EVP_PKEY* pkey);
    EVP_MD_CTX* EVP_MD_CTX_new();
    void EVP_MD_CTX_free(EVP_MD_CTX* ctx);
    const(EVP_MD)* EVP_sha256();
    int EVP_DigestVerifyInit(EVP_MD_CTX* ctx, void** pctx, const(EVP_MD)* type, ENGINE* e, EVP_PKEY* pkey);
    int EVP_DigestUpdate(EVP_MD_CTX* ctx, const(void)* d, size_t cnt);
    int EVP_DigestVerifyFinal(EVP_MD_CTX* ctx, const(ubyte)* sig, size_t siglen);
}

private bool rsaSha256Verify(string pem, const(ubyte)[] data, const(ubyte)[] sig) @trusted {
    auto bio = BIO_new_mem_buf(pem.ptr, cast(int) pem.length);
    if (bio is null) return false;
    scope (exit) BIO_free(bio);
    auto key = PEM_read_bio_PUBKEY(bio, null, null, null);
    if (key is null) throw new JwtException("invalid verification key");
    scope (exit) EVP_PKEY_free(key);
    auto ctx = EVP_MD_CTX_new();
    if (ctx is null) return false;
    scope (exit) EVP_MD_CTX_free(ctx);
    if (EVP_DigestVerifyInit(ctx, null, EVP_sha256(), null, key) != 1) return false;
    if (EVP_DigestUpdate(ctx, data.ptr, data.length) != 1) return false;
    return EVP_DigestVerifyFinal(ctx, sig.ptr, sig.length) == 1;
}

unittest {
    auto claims = Json(["sub": Json("u1"), "exp": Json(2_000_000_000L), "iss": Json("me"), "aud": Json("app")]);
    auto token = signHS256(claims, "secret");
    auto d = verifyHS256(token, "secret");
    assert(d.claims["sub"].get!string == "u1");
    checkClaims(d.claims, 1_900_000_000L, "me", "app");

    bool rejected;
    try verifyHS256(token, "other"); catch (JwtException) rejected = true;
    assert(rejected);

    // alg=none must be rejected
    auto parts = token.split(".");
    auto none = base64UrlEncode(`{"alg":"none"}`.representation) ~ "." ~ parts[1] ~ ".x";
    rejected = false;
    try verifyHS256(none, "secret"); catch (JwtException) rejected = true;
    assert(rejected);

    rejected = false;
    try checkClaims(d.claims, 2_100_000_000L); catch (JwtException) rejected = true;
    assert(rejected);

    // malformed input must be rejected, never crash
    foreach (bad; ["x", "a.b", "a.b.c", "!!!.e30.x", "eyJ.eyJ.xxxxx"]) {
        rejected = false;
        try verifyHS256(bad, "secret"); catch (JwtException) rejected = true;
        assert(rejected, bad);
    }

    // RFC 4231 test case 2 (HMAC-SHA256)
    import std.digest : toHexString, LetterCase;
    auto mac = hs256("Jefe".representation, "what do ya want for nothing?".representation);
    assert(toHexString!(LetterCase.lower)(mac) == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");
}
