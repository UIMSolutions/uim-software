/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.application.services.password_policy;

import std.algorithm.searching : any, canFind;
import std.ascii : isDigit, isLower, isUpper, isAlphaNum;
import std.string : toLower;
import uim.platform.eam.domain;

@safe:

/// Longest accepted password (bytes); bounds the work of hashing untrusted input.
enum size_t maxPasswordLength = 256;

/// User names: 3 to 64 lower-case letters, digits, '.', '_', '-' or '@'.
bool isValidUsername(string name) pure nothrow @nogc {
    if (name.length < 3 || name.length > 64) return false;
    foreach (ch; name)
        if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '.' || ch == '_' || ch == '-' || ch == '@'))
            return false;
    return true;
}

/// name@domain.tld without blanks or control characters.
bool isPlausibleEmail(string s) pure {
    import std.string : indexOf, lastIndexOf;
    if (s.length > 254) return false;
    foreach (ch; s)
        if (ch <= ' ' || ch == 0x7F) return false;
    immutable at = s.indexOf('@');
    immutable dot = s.lastIndexOf('.');
    return at > 0 && dot > at + 1 && dot < cast(long) s.length - 1 && s.indexOf('@', at + 1) < 0;
}

/// Minimum password policy of the local IAM.
FieldError[] checkPassword(string password, string username, size_t minLength = 10) {
    import std.conv : to;

    FieldError[] errors;
    if (password.length < minLength)
        errors ~= FieldError("password", "validation.passwordLength", [minLength.to!string]);
    if (password.length > maxPasswordLength)
        errors ~= FieldError("password", "validation.passwordTooLong", [maxPasswordLength.to!string]);
    if (!password.any!isUpper || !password.any!isLower || !password.any!isDigit)
        errors ~= FieldError("password", "validation.passwordComplexity");
    if (username.length && password.toLower.canFind(username.toLower))
        errors ~= FieldError("password", "validation.passwordUsername");
    return errors;
}

unittest {
    assert(checkPassword("Secret12345", "admin").length == 0);
    assert(checkPassword("short", "admin").length == 2);
    assert(checkPassword("Admin123456", "admin").length == 1);
    import std.array : replicate;
    assert(checkPassword("Secret123".replicate(40), "admin").length == 1);
    assert(isValidUsername("pia.planner@acme-1") && !isValidUsername("ab") && !isValidUsername("Pia") && !isValidUsername("a b c")
        && !isValidUsername("a\nbc"));
    assert(isPlausibleEmail("a@b.de") && !isPlausibleEmail("a@b") && !isPlausibleEmail("a b@c.de") && !isPlausibleEmail("a@b@c.de"));
}
