module uim.platform.cve.infrastructure.configuration.i18n;

import std.algorithm.searching : canFind;
import std.array : split;
import std.conv : to;
import std.string : strip, toLower;
import uim.i18n : I18nCatalog, parseProperties;

@safe:

/// English, the national languages of all NATO members, and Japanese.
/// cnr = Montenegrin; "no" is Norwegian Bokmål (browsers send nb).
immutable string[] supportedLanguages = [
    "en", "bg", "cnr", "cs", "da", "de", "el", "es", "et", "fi", "fr", "hr", "hu", "is", "it", "ja",
    "lb", "lt", "lv", "mk", "nl", "no", "pl", "pt", "ro", "sk", "sl", "sq", "sv", "tr"
];

/// Code and own name of every language, for selection lists.
immutable string[2][] languageNames = [
    ["cnr", "Crnogorski"],
    ["da", "Dansk"],
    ["de", "Deutsch"],
    ["et", "Eesti"],
    ["en", "English"],
    ["es", "Español"],
    ["fr", "Français"],
    ["hr", "Hrvatski"],
    ["it", "Italiano"],
    ["lv", "Latviešu"],
    ["lt", "Lietuvių"],
    ["lb", "Lëtzebuergesch"],
    ["hu", "Magyar"],
    ["nl", "Nederlands"],
    ["no", "Norsk"],
    ["pl", "Polski"],
    ["pt", "Português"],
    ["ro", "Română"],
    ["sq", "Shqip"],
    ["sk", "Slovenčina"],
    ["sl", "Slovenščina"],
    ["fi", "Suomi"],
    ["sv", "Svenska"],
    ["tr", "Türkçe"],
    ["is", "Íslenska"],
    ["cs", "Čeština"],
    ["el", "Ελληνικά"],
    ["bg", "Български"],
    ["mk", "Македонски"],
    ["ja", "日本語"],
];

/// Language tag for HTML and HTTP.
string languageTag(string language) { return language == "cnr" ? "sr-Latn-ME" : language; }

/// Text catalogs of all languages, compiled in from frontend/i18n.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;

    this() {
        static foreach (l; supportedLanguages)
            catalogs[l] = parseProperties(cast(const(ubyte)[]) import("i18n_" ~ l ~ ".properties"), l);
    }

    /// Best supported language of an Accept-Language header, by quality; English otherwise.
    string negotiate(string header) const {
        string best = "en";
        double bestQuality = 0;
        foreach (part; header.split(",")) {
            auto pieces = part.split(";");
            if (!pieces.length) continue;
            double quality = 1;
            foreach (p; pieces[1 .. $])
                if (p.strip.length > 2 && p.strip[0 .. 2] == "q=")
                    try quality = p.strip[2 .. $].to!double; catch (Exception) quality = 0;
            auto language = resolve(pieces[0].strip);
            if (language.length && quality > bestQuality) {
                best = language;
                bestQuality = quality;
            }
        }
        return best;
    }

    /// Supported language of a language tag; "" when there is none.
    static string resolve(string tag) {
        auto t = tag.toLower;
        // Montenegrin has no two-letter code: browsers send Serbian (Latin) for Montenegro.
        if (t == "sr-latn-me" || t == "sr-me") return "cnr";
        auto primary = t.split("-");
        if (!primary.length) return "";
        auto l = primary[0] == "nb" || primary[0] == "nn" ? "no" : primary[0];
        return supportedLanguages.canFind(l) ? l : "";
    }

    string text(string language, string key) const {
        string message;
        if (auto c = language in catalogs) message = c.get(key);
        if (!message.length) message = catalogs["en"].get(key);
        return message.length ? message : key;
    }
}

unittest {
    import std.algorithm.searching : any, findSplit;
    import std.string : lineSplitter;

    auto m = new MessageCatalogs;
    foreach (l; supportedLanguages) {
        assert(languageNames.any!(n => n[0] == l), l);
        // every catalog is complete and has the same placeholders
        foreach (line; import("i18n_en.properties").lineSplitter) {
            auto parts = line.findSplit("=");
            if (!parts[1].length || line[0] == '#') continue;
            auto key = parts[0], text = parts[2];
            auto translated = m.catalogs[l].get(key);
            assert(translated.length, l ~ ": " ~ key);
            assert(translated.canFind("{0}") == text.canFind("{0}"), l ~ ": " ~ key);
        }
    }
    assert(m.negotiate("de-AT,de;q=0.9,en;q=0.8") == "de");
    assert(m.negotiate("ko, ja;q=0.5, en;q=0.4") == "ja");
    assert(m.negotiate("nb-NO") == "no" && m.negotiate("sr-Latn-ME") == "cnr");
    assert(m.negotiate("xx") == "en" && m.negotiate("") == "en" && m.negotiate(",;,") == "en");
    foreach (l; supportedLanguages) {
        assert(m.text(l, "errorCredentials").length && m.text(l, "errorCredentials") != "errorCredentials", l);
        if (l != "en") assert(m.text(l, "errorCredentials") != m.text("en", "errorCredentials"), l);
    }
}
