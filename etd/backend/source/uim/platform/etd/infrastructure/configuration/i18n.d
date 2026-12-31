/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.configuration.i18n;

import std.algorithm.mutation : SwapStrategy;
import std.algorithm.sorting : sort;
import std.array : replace, split;
import std.conv : to;
import std.string : indexOf, startsWith, strip;
import uim.i18n : I18nCatalog, parseProperties;
import uim.platform.etd.domain.types.languages;

@safe:

/// Backend message catalogs of all supported languages for localized API errors.
/// The .properties files are embedded at compile time from data/i18n.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;
    enum string fallback = defaultLanguage;

    this() {
        static foreach (lang; supportedLanguages) {
            catalogs[lang] = parseProperties(cast(const(ubyte)[]) import(lang == defaultLanguage
                ? "messages.properties" : "messages_" ~ lang ~ ".properties"), lang);
        }
    }

    string[] languages() const {
        return supportedLanguages.dup;
    }

    /// Picks the best supported language of an Accept-Language header (or "sap-language" / "lang"),
    /// honouring the quality values.
    string negotiate(string acceptLanguage) const {
        static struct Wish {
            string language;
            double quality;
        }

        Wish[] wishes;
        foreach (part; acceptLanguage.split(",")) {
            auto fields = part.split(";");
            if (!fields.length) continue;
            auto language = normalizeLanguage(fields[0]);
            double quality = 1;
            foreach (f; fields[1 .. $]) {
                if (!f.strip.startsWith("q=")) continue;
                try quality = f.strip[2 .. $].to!double;
                catch (Exception) quality = 0;
            }
            if (language.length && quality > 0) wishes ~= Wish(language, quality);
        }
        if (!wishes.length) return fallback;
        wishes.sort!((a, b) => a.quality > b.quality, SwapStrategy.stable);
        return wishes[0].language;
    }

    /// Text of a key with {0}, {1}, … placeholders replaced; falls back to English, then to the key.
    string text(string language, string key, const(string)[] args = null) const {
        string message;
        if (auto c = language in catalogs) message = c.get(key);
        if (!message.length) message = catalogs[fallback].get(key);
        if (!message.length) message = key;
        foreach (i, a; args)
            message = message.replace("{" ~ i.to!string ~ "}", a);
        return message;
    }
}

unittest {
    auto m = new MessageCatalogs;
    assert(m.negotiate("de-DE,de;q=0.9,en;q=0.8") == "de");
    assert(m.negotiate("zh-CN") == "en" && m.negotiate("") == "en");
    assert(m.text("de", "error.notFound", ["incidents", "I1"]) != m.text("en", "error.notFound", ["incidents", "I1"]));
    assert(m.negotiate("en;q=0.5,ja-JP;q=0.9") == "ja");
    assert(m.negotiate("nn-NO") == "nb" && m.negotiate("csb") == "en");
    assert(m.text("de", "unknown.key") == "unknown.key");
}

/// Every catalog has every key with the same placeholders as the English one.
unittest {
    import std.algorithm.searching : canFind;

    static string[] keysOf(string properties) {
        string[] keys;
        foreach (line; properties.split("\n"))
            if (line.length && line[0] != '#' && line.indexOf('=') > 0) keys ~= line[0 .. line.indexOf('=')];
        return keys;
    }

    auto m = new MessageCatalogs;
    foreach (key; keysOf(import("messages.properties"))) {
        auto english = m.catalogs["en"].get(key);
        foreach (lang; supportedLanguages) {
            auto text = m.catalogs[lang].get(key);
            assert(text.length, lang ~ " misses " ~ key);
            foreach (p; ["{0}", "{1}"])
                assert(text.canFind(p) == english.canFind(p), lang ~ " " ~ key ~ " " ~ p);
        }
    }
}
