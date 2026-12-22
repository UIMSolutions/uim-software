/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.services.password_policy;

import std.algorithm.searching : any, canFind;
import std.ascii : isDigit, isLower, isUpper, isAlphaNum;
import std.string : toLower;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// Minimum password policy of the local IAM.
FieldError[] checkPassword(string password, string username, size_t minLength = 10) {
    import std.conv : to;

    FieldError[] errors;
    if (password.length < minLength)
        errors ~= FieldError("password", "validation.passwordLength", [minLength.to!string]);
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
}
