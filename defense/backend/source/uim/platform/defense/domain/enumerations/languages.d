/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.enumerations.languages;

@safe:

/// Language of the user interface and of API messages.
struct Language {
    string code;   /// catalog suffix: ISO 639-1, or ISO 639-2 where no two-letter code exists (cnr)
    string name;   /// name in the language itself
}

/// Official languages of the NATO member states, plus Japanese. Sorted by native name; this list is the
/// single source for the message catalogs, language menus and validation of the user language.
/// (frontend/model/languages.js holds the same list; tests/i18n_check.py compares them.)
static immutable Language[] supportedLanguages = [
    {"cs", "Čeština"},
    {"cnr", "Crnogorski"},
    {"da", "Dansk"},
    {"de", "Deutsch"},
    {"et", "Eesti"},
    {"en", "English"},
    {"es", "Español"},
    {"fr", "Français"},
    {"hr", "Hrvatski"},
    {"is", "Íslenska"},
    {"it", "Italiano"},
    {"lv", "Latviešu"},
    {"lb", "Lëtzebuergesch"},
    {"lt", "Lietuvių"},
    {"hu", "Magyar"},
    {"nl", "Nederlands"},
    {"nb", "Norsk bokmål"},
    {"pl", "Polski"},
    {"pt", "Português"},
    {"ro", "Română"},
    {"sq", "Shqip"},
    {"sk", "Slovenčina"},
    {"sl", "Slovenščina"},
    {"fi", "Suomi"},
    {"sv", "Svenska"},
    {"tr", "Türkçe"},
    {"el", "Ελληνικά"},
    {"bg", "Български"},
    {"mk", "Македонски"},
    {"ja", "日本語"},
];

bool isSupportedLanguage(string code) pure nothrow @nogc {
    foreach (ref l; supportedLanguages)
        if (l.code == code) return true;
    return false;
}

/// Maps a BCP 47 tag ("pt-BR", "nn-NO", "sr-Latn-ME") to a supported code, or "" if there is none.
string matchLanguage(string tag) pure {
    import std.algorithm.searching : endsWith, startsWith;
    import std.array : replace;
    import std.string : indexOf, strip, toLower;

    auto t = tag.strip.toLower.replace("_", "-");
    if (t.startsWith("sr") && t.endsWith("-me")) return "cnr";   // how browsers tag Montenegrin
    immutable dash = t.indexOf('-');
    auto primary = dash < 0 ? t : t[0 .. dash];
    if (primary == "no" || primary == "nn") primary = "nb";
    return isSupportedLanguage(primary) ? primary : "";
}

unittest {
    assert(supportedLanguages.length == 30);
    assert(matchLanguage("de-AT") == "de");
    assert(matchLanguage("nn-NO") == "nb");
    assert(matchLanguage("sr-Latn-ME") == "cnr");
    assert(matchLanguage("sr-RS") == "");
    assert(matchLanguage("est") == "");   // no prefix match: "est" is not "es"
}
