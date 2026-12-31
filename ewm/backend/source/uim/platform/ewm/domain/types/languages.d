/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.types.languages;

import std.string : indexOf, strip, toLower;

@safe:

/// A user interface language. `code` is used in file names, user records and API responses.
struct Language {
    string code;   /// language code, e.g. "de"
    string name;   /// native name, e.g. "Deutsch"
}

/// Official languages of all NATO member states, plus Japanese. English is the fallback.
/// Keep in sync with frontend/languages.js (checked by tests/check_i18n.py).
immutable Language[] supportedLanguages = [
    Language("en", "English"),
    Language("bg", "Български"),
    Language("cnr", "Crnogorski"),
    Language("cs", "Čeština"),
    Language("da", "Dansk"),
    Language("de", "Deutsch"),
    Language("el", "Ελληνικά"),
    Language("es", "Español"),
    Language("et", "Eesti"),
    Language("fi", "Suomi"),
    Language("fr", "Français"),
    Language("hr", "Hrvatski"),
    Language("hu", "Magyar"),
    Language("is", "Íslenska"),
    Language("it", "Italiano"),
    Language("ja", "日本語"),
    Language("lb", "Lëtzebuergesch"),
    Language("lt", "Lietuvių"),
    Language("lv", "Latviešu"),
    Language("mk", "Македонски"),
    Language("nl", "Nederlands"),
    Language("no", "Norsk"),
    Language("pl", "Polski"),
    Language("pt", "Português"),
    Language("ro", "Română"),
    Language("sk", "Slovenčina"),
    Language("sl", "Slovenščina"),
    Language("sq", "Shqip"),
    Language("sv", "Svenska"),
    Language("tr", "Türkçe"),
];

enum string fallbackLanguage = "en";

bool isSupportedLanguage(string code) pure nothrow {
    foreach (ref l; supportedLanguages)
        if (l.code == code) return true;
    return false;
}

/// Supported language of a BCP 47 tag ("de-AT" → "de", "nb-NO" → "no", "sr-Latn-ME" → "cnr"), "" if there is none.
string languageOfTag(string tag) pure {
    auto t = tag.strip.toLower;
    if (t == "sr-me" || t == "sr-latn-me" || t == "sr_me")
        return "cnr";
    foreach (i, ch; t)
        if (ch == '-' || ch == '_') {
            t = t[0 .. i];
            break;
        }
    if (t == "nb" || t == "nn")
        return "no";
    return isSupportedLanguage(t) ? t : "";
}

/// Best supported language of an Accept-Language header, honouring q-values; English if nothing matches.
string negotiateLanguage(string acceptLanguage) pure {
    import std.array : split;
    import std.conv : ConvException, to;

    string best;
    double bestWeight = 0;
    foreach (part; acceptLanguage.split(",")) {
        auto semi = part.indexOf(';');
        auto code = languageOfTag(semi >= 0 ? part[0 .. semi] : part);
        if (!code.length) continue;
        double weight = 1;
        if (semi >= 0) {
            auto parameter = part[semi + 1 .. $].strip;
            if (parameter.length > 2 && parameter[0 .. 2] == "q=") {
                try weight = parameter[2 .. $].strip.to!double;
                catch (ConvException) weight = 0;
            }
        }
        if (weight > bestWeight) {
            best = code;
            bestWeight = weight;
        }
    }
    return best.length ? best : fallbackLanguage;
}

unittest {
    assert(supportedLanguages.length == 30);
    assert(languageOfTag("de-AT") == "de" && languageOfTag("nb-NO") == "no" && languageOfTag("sr-Latn-ME") == "cnr");
    assert(languageOfTag("zh-CN") == "" && languageOfTag("") == "");
    assert(negotiateLanguage("de-DE,de;q=0.9,en;q=0.8") == "de");
    assert(negotiateLanguage("en;q=0.3, ja;q=0.9") == "ja");
    assert(negotiateLanguage("zh-CN, *;q=0.1") == "en" && negotiateLanguage("fr;q=0, tr;q=x") == "en");
}
