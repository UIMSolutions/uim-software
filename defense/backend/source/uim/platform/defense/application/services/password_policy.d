/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.services.password_policy;

import std.algorithm.searching : any, canFind;
import std.ascii : isDigit;
import std.range : walkLength;
import std.string : toLower;
import std.uni : isLower, isUpper;
import std.utf : byDchar;
import uim.platform.defense.domain;

@safe:

/// Upper bound: keeps the hashing effort of a request small.
enum size_t maxPasswordLength = 128;

/// Minimum password policy of the local IAM. Letters of all scripts count (e.g. Greek or Cyrillic).
FieldError[] checkPassword(string password, string username, size_t minLength = 10) {
    import std.conv : to;

    FieldError[] errors;
    immutable length = password.byDchar.walkLength;
    if (length > maxPasswordLength)
        return [FieldError("password", "validation.passwordMax", [maxPasswordLength.to!string])];
    if (length < minLength)
        errors ~= FieldError("password", "validation.passwordLength", [minLength.to!string]);
    if (!password.byDchar.any!isUpper || !password.byDchar.any!isLower || !password.byDchar.any!isDigit)
        errors ~= FieldError("password", "validation.passwordComplexity");
    if (username.length && password.toLower.canFind(username.toLower))
        errors ~= FieldError("password", "validation.passwordUsername");
    return errors;
}

unittest {
    assert(checkPassword("Secret12345", "admin").length == 0);
    assert(checkPassword("short", "admin").length == 2);
    assert(checkPassword("Admin123456", "admin").length == 1);
    assert(checkPassword("Κωδικός12345", "admin").length == 0);
    assert(checkPassword("ÄÖ1ää", "admin").length == 1);   // characters, not bytes, are counted

    import std.array : replicate;
    assert(checkPassword("Aa1" ~ "x".replicate(200), "admin")[0].messageKey == "validation.passwordMax");
}
