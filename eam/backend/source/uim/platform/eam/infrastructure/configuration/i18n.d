/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.configuration.i18n;

import std.array : replace, split;
import std.conv : ConvException, to;
import std.string : indexOf, strip, toLower;
import uim.i18n : I18nCatalog, I18nMergeMode, parseProperties;
import uim.platform.eam.domain.types.languages : isSupportedLanguage, supportedLanguages;

@safe:

/// Backend message catalogs in all supported languages: localized API errors (messages*.properties) and the texts
/// of the server-side web UI (ui*.properties). The .properties files are embedded at compile time from data/i18n.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;
    enum string fallback_ = "en";

    this() {
        static foreach (l; supportedLanguages) {{
            enum suffix = l.code == fallback_ ? "" : "_" ~ l.code;
            auto catalog = parseProperties(cast(const(ubyte)[]) import("messages" ~ suffix ~ ".properties"), l.code);
            catalog.merge(parseProperties(cast(const(ubyte)[]) import("ui" ~ suffix ~ ".properties"), l.code),
                I18nMergeMode.keepExisting);
            catalogs[l.code] = catalog;
        }}
    }

    string[] languages() const {
        string[] codes;
        foreach (ref l; supportedLanguages) codes ~= l.code;
        return codes;
    }

    /// Best supported language of an Accept-Language header (or "sap-language" / "lang"): highest quality first,
    /// regional variants match their language ("fr-BE" → "fr"), English when nothing matches.
    string negotiate(string acceptLanguage) const {
        string best = fallback_;
        double bestQuality = 0;
        foreach (part; acceptLanguage.split(",")) {
            auto fields = part.split(";");
            if (!fields.length) continue;
            auto tag = fields[0].strip.toLower;
            foreach (i, ch; tag)
                if (ch == '-' || ch == '_') {
                    tag = tag[0 .. i];
                    break;
                }
            if (!isSupportedLanguage(tag)) continue;
            double quality = 1;
            foreach (f; fields[1 .. $]) {
                auto p = f.strip;
                if (p.length > 2 && p[0 .. 2] == "q=") {
                    try quality = p[2 .. $].to!double;
                    catch (ConvException) quality = 0;
                }
            }
            if (quality > bestQuality) {
                best = tag;
                bestQuality = quality;
            }
        }
        return best;
    }

    /// Text of a key with {0}, {1}, … placeholders replaced; falls back to English, then to the key.
    string text(string language, string key, const(string)[] args = null) const {
        return textOr(language, key, key, args);
    }

    /// Text of a key; falls back to English, then to `fallback` (e.g. a humanized field name).
    string textOr(string language, string key, string fallback, const(string)[] args = null) const {
        string message;
        if (auto c = language in catalogs) message = c.get(key);
        if (!message.length) message = catalogs[fallback_].get(key);
        if (!message.length) message = fallback;
        foreach (i, a; args)
            message = message.replace("{" ~ i.to!string ~ "}", a);
        return message;
    }
}

unittest {
    auto m = new MessageCatalogs;
    assert(m.negotiate("de-DE,de;q=0.9,en;q=0.8") == "de");
    assert(m.negotiate("fr-BE") == "fr" && m.negotiate("ja") == "ja" && m.negotiate("JA_jp") == "ja");
    assert(m.negotiate("en;q=0.5, ja;q=0.9") == "ja" && m.negotiate("de;q=0, en") == "en");
    assert(m.negotiate("it-IT") == "en" && m.negotiate("den") == "en" && m.negotiate("") == "en" && m.negotiate(",;q=x") == "en");
    assert(m.text("de", "error.notFound", ["releases", "R1"]) != m.text("en", "error.notFound", ["releases", "R1"]));
    assert(m.text("de", "unknown.key") == "unknown.key");
    assert(m.textOr("de", "field.unknownField", "Unknown Field") == "Unknown Field");
    assert(m.text("de", "ui.signIn") == "Anmelden" && m.text("en", "ui.signIn") == "Sign in");
    assert(m.text("fr", "ui.signIn") == "Se connecter" && m.text("ja", "ui.signIn") == "サインイン");
}

// Every language has the same keys and placeholders as English.
unittest {
    import std.algorithm.iteration : map;
    import std.algorithm.sorting : sort;
    import std.array : array;
    import std.format : format;
    import std.regex : ctRegex, matchAll;

    static string[string] entries(string text) {
        string[string] result;
        foreach (line; text.split("\n")) {
            auto eq = line.indexOf('=');
            if (eq > 0 && line[0] != '#') result[line[0 .. eq]] = line[eq + 1 .. $];
        }
        return result;
    }

    static string[] placeholders(string text) @trusted {
        auto r = text.matchAll(ctRegex!`\{\d+\}`).map!(m => m.hit).array;
        r.sort();
        return r;
    }

    static foreach (file; ["messages", "ui"]) {{
        auto english = entries(import(file ~ ".properties"));
        assert(english.length > 50);
        static foreach (l; supportedLanguages)
            static if (l.code != MessageCatalogs.fallback_) {{
                auto other = entries(import(file ~ "_" ~ l.code ~ ".properties"));
                foreach (key, text; english) {
                    assert(key in other && other[key].strip.length, format("%s: %s is missing", l.code, key));
                    assert(placeholders(text) == placeholders(other[key]), format("%s: placeholders of %s", l.code, key));
                }
                foreach (key; other.byKey) assert(key in english, format("%s: %s is unknown", l.code, key));
            }}
    }}
}
