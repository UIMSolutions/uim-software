/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.infrastructure.security.jwt;

import std.array : split, join;
import std.base64 : Base64URLNoPadding, Base64Exception;
import std.digest.hmac : HMAC;
import std.digest.sha : SHA256;
import std.string : replace, strip, indexOf;
import vibe.data.json;

@safe:

/// A decoded but not yet verified JWT.
struct JwtParts {
    Json header;
    Json payload;
    string signingInput;
    ubyte[] signature;
}

/// Minimal JWS compact serialization for HS256 (sign + verify) and RS256 (verify).
struct Jwt {
    static string signHS256(Json payload, const(ubyte)[] secret) {
        auto header = Json(["alg": Json("HS256"), "typ": Json("JWT")]);
        immutable input = b64(cast(const(ubyte)[]) header.toString) ~ "." ~ b64(cast(const(ubyte)[]) payload.toString);
        return input ~ "." ~ b64(hmacSha256(secret, cast(const(ubyte)[]) input));
    }

    static bool decode(string token, out JwtParts parts, out string error) @trusted {
        auto segs = token.split(".");
        if (segs.length != 3) { error = "tokenMalformed"; return false; }
        try {
            parts.header = parseJsonString(cast(string) Base64URLNoPadding.decode(segs[0]));
            parts.payload = parseJsonString(cast(string) Base64URLNoPadding.decode(segs[1]));
            parts.signature = Base64URLNoPadding.decode(segs[2]);
        } catch (Exception) {
            error = "tokenMalformed";
            return false;
        }
        if (parts.header.type != Json.Type.object || parts.payload.type != Json.Type.object) {
            error = "tokenMalformed";
            return false;
        }
        parts.signingInput = segs[0] ~ "." ~ segs[1];
        return true;
    }

    static bool verifyHS256(in JwtParts parts, const(ubyte)[] secret) {
        return constantTimeEquals(hmacSha256(secret, cast(const(ubyte)[]) parts.signingInput), parts.signature);
    }

    /// Verifies an RS256 signature with a PEM public key (XSUAA "verificationkey").
    static bool verifyRS256(in JwtParts parts, string pemPublicKey) @trusted {
        import deimos.openssl.bio : BIO_new_mem_buf, BIO_free;
        import deimos.openssl.evp;
        import deimos.openssl.pem : PEM_read_bio_PUBKEY;

        immutable pem = normalizePem(pemPublicKey);
        if (pem.length == 0) return false;
        auto bio = BIO_new_mem_buf(cast(void*) pem.ptr, cast(int) pem.length);
        if (bio is null) return false;
        scope (exit) BIO_free(bio);
        auto key = PEM_read_bio_PUBKEY(bio, null, null, null);
        if (key is null) return false;
        scope (exit) EVP_PKEY_free(key);
        auto ctx = EVP_MD_CTX_new();
        if (ctx is null) return false;
        scope (exit) EVP_MD_CTX_free(ctx);
        if (EVP_DigestVerifyInit(ctx, null, EVP_sha256(), null, key) != 1) return false;
        if (EVP_DigestUpdate(ctx, parts.signingInput.ptr, parts.signingInput.length) != 1) return false;
        return EVP_DigestVerifyFinal(ctx, cast(ubyte*) parts.signature.ptr, parts.signature.length) == 1;
    }

    /// XSUAA delivers keys with or without line breaks; rebuild a canonical PEM block.
    static string normalizePem(string key) {
        enum begin = "-----BEGIN PUBLIC KEY-----", end = "-----END PUBLIC KEY-----";
        auto body = key.replace(begin, "").replace(end, "").replace("\\n", "")
            .replace("\n", "").replace("\r", "").replace(" ", "").strip;
        if (body.length == 0) return null;
        string[] lines;
        for (size_t i = 0; i < body.length; i += 64)
            lines ~= body[i .. (i + 64 < body.length ? i + 64 : body.length)];
        return begin ~ "\n" ~ lines.join("\n") ~ "\n" ~ end ~ "\n";
    }

    static ubyte[32] hmacSha256(const(ubyte)[] key, const(ubyte)[] data) {
        auto mac = HMAC!SHA256(key);
        mac.put(data);
        return mac.finish();
    }

    static string b64(const(ubyte)[] data) {
        return Base64URLNoPadding.encode(data).idup;
    }

    static bool constantTimeEquals(const(ubyte)[] a, const(ubyte)[] b) pure nothrow @nogc {
        if (a.length != b.length) return false;
        ubyte diff;
        foreach (i; 0 .. a.length) diff |= a[i] ^ b[i];
        return diff == 0;
    }
}
