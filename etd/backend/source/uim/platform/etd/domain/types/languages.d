/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.types.languages;

import std.algorithm.searching : canFind;
import std.array : split;
import std.string : replace, strip, toLower;

@safe:

/// Languages of the application: every national official language of the NATO member states, plus Japanese.
/// ISO 639 codes; Montenegrin is "cnr", Norwegian is Bokmål ("nb").
/// Each needs data/i18n/messages_<code>.properties here and an entry in frontend/model/languages.js.
enum string[] supportedLanguages = [
    "en", "bg", "cnr", "cs", "da", "de", "el", "es", "et", "fi", "fr", "hr", "hu", "is", "it", "ja",
    "lb", "lt", "lv", "mk", "nb", "nl", "pl", "pt", "ro", "sk", "sl", "sq", "sv", "tr"
];

enum string defaultLanguage = "en";

/// Maps a BCP 47 tag ("de-AT", "nn-NO", "sr-Latn-ME") to a supported language, or "" if there is none.
string normalizeLanguage(string tag) {
    auto parts = tag.strip.toLower.replace("_", "-").split("-");
    if (!parts.length) return "";
    switch (parts[0]) {
    case "no", "nn": return "nb";
    case "sh": return "cnr";
    case "sr": return parts.canFind("me") ? "cnr" : "";
    default: return supportedLanguages.canFind(parts[0]) ? parts[0] : "";
    }
}

unittest {
    assert(normalizeLanguage("de-AT") == "de");
    assert(normalizeLanguage("pt_PT") == "pt");
    assert(normalizeLanguage("nn-NO") == "nb");
    assert(normalizeLanguage("sr-Latn-ME") == "cnr");
    assert(normalizeLanguage("csb") == "");      // Kashubian is not Czech
    assert(normalizeLanguage("") == "" && normalizeLanguage("*") == "");
}
