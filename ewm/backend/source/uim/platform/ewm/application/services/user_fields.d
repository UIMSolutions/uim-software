/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.application.services.user_fields;

import std.algorithm.searching : all, count;
import std.string : indexOf, strip;
import vibe.data.json : Json;
import uim.platform.ewm.domain;

@safe:

/// Rules for user attributes, shared by user administration and the own profile.

/// Applies display name, e-mail and language of a payload; absent fields stay unchanged.
void applyProfile(ref User user, Json payload, ref FieldError[] errors) {
    if (payload.type != Json.Type.object) {
        errors ~= FieldError("", "validation.object");
        return;
    }
    string value;
    if (textField(payload, "displayName", value, errors))
        user.displayName = value;
    if (textField(payload, "email", value, errors)) {
        user.email = value;
        if (value.length && !isEmail(value))
            errors ~= FieldError("email", "validation.email");
    }
    if (textField(payload, "language", value, errors)) {
        user.language = value;
        if (!isSupportedLanguage(value))
            errors ~= FieldError("language", "validation.language");
    }
}

/// 3 to 64 characters: a-z, 0-9 and . _ @ - (names are stored in lower case).
bool isUsername(string name) pure {
    return name.length >= 3 && name.length <= 64
        && name.all!(ch => (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
            || ch == '.' || ch == '_' || ch == '@' || ch == '-');
}

/// Plausibility check only: one @ with text around it and a dot in the domain, no blanks or control characters.
bool isEmail(string value) pure {
    immutable at = value.indexOf('@');
    if (at < 1 || value.length > 254 || value.count('@') != 1 || !value.all!(ch => ch > ' ' && ch != '<' && ch != '>'))
        return false;
    auto host = value[at + 1 .. $];
    immutable dot = host.indexOf('.');
    return dot > 0 && host[$ - 1] != '.';
}

private bool textField(Json payload, string key, out string value, ref FieldError[] errors) {
    auto p = key in payload;
    if (p is null) return false;
    if (p.type != Json.Type.string) {
        errors ~= FieldError(key, "validation.type");
        return false;
    }
    value = p.get!string.strip;
    return true;
}

unittest {
    assert(isUsername("max.meier-2") && !isUsername("ab") && !isUsername("a b c") && !isUsername("<script>"));
    assert(isEmail("a@b.example") && !isEmail("a@b") && !isEmail("a b@c.de") && !isEmail("@c.de") && !isEmail("a@@c.de"));
}
