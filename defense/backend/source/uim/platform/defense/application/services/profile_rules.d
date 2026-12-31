/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.services.profile_rules;

import uim.platform.defense.domain;

@safe:

/// Checks the personal data of a user (administration and own profile).
FieldError[] checkProfile(const ref User user) {
    FieldError[] errors;
    if (user.email.length && !isEmail(user.email))
        errors ~= FieldError("email", "validation.email");
    if (!isSupportedLanguage(user.language))
        errors ~= FieldError("language", "validation.language", [user.language]);
    return errors;
}

/// Plausibility check only: one @, a non-empty local part, a dot inside the domain and no white space.
bool isEmail(string email) pure {
    import std.string : indexOf, indexOfAny, lastIndexOf;
    immutable at = email.indexOf('@');
    if (email.length > 254 || at < 1 || at != email.lastIndexOf('@') || email.indexOfAny(" \t\r\n<>,;") >= 0) return false;
    auto domain = email[at + 1 .. $];
    immutable dot = domain.lastIndexOf('.');
    return dot > 0 && dot + 1 < domain.length;
}

unittest {
    assert(isEmail("a@example.org"));
    assert(!isEmail("a@b") && !isEmail("a b@example.org") && !isEmail("@example.org") && !isEmail("a@b@c.org"));
}
