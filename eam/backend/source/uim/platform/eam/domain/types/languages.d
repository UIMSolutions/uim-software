/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.types.languages;

@safe:

/// A user interface language: ISO 639-1 code and the name in the language itself.
struct Language {
    string code;
    string nativeName;
}

/// Supported languages: the official NATO languages (English, French), Japanese and German.
/// To add one: extend this list and add messages_<code>.properties and ui_<code>.properties (data/i18n).
static immutable Language[] supportedLanguages = [
    Language("en", "English"), Language("fr", "Français"), Language("de", "Deutsch"), Language("ja", "日本語"),
];

bool isSupportedLanguage(string code) pure nothrow @nogc {
    foreach (ref l; supportedLanguages)
        if (l.code == code) return true;
    return false;
}

/// Native name of a language; "" for an unknown code.
string languageName(string code) pure nothrow @nogc {
    foreach (ref l; supportedLanguages)
        if (l.code == code) return l.nativeName;
    return "";
}

unittest {
    assert(isSupportedLanguage("ja") && isSupportedLanguage("fr") && !isSupportedLanguage("") && !isSupportedLanguage("xx"));
    assert(languageName("de") == "Deutsch" && languageName("xx") == "");
}
