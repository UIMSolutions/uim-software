/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.configuration.i18n;

import std.algorithm.iteration : splitter;
import std.array : replace;
import std.conv : ConvException, to;
import std.string : indexOf, strip;
import uim.i18n : I18nCatalog, I18nMergeMode, parseProperties;
import uim.platform.defense.domain.enumerations.languages;

@safe:

/// Message catalogs of all supported languages: localized API errors (messages*.properties) and the texts of
/// the server-rendered web UI (ui*.properties). The .properties files are embedded at compile time from
/// data/i18n. API messages win when a key exists in both; missing keys fall back to English.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;
    private string[] codes;
    enum string fallback = "en";

    this() {
        static foreach (l; supportedLanguages) {{
            enum suffix = l.code == fallback ? "" : "_" ~ l.code;
            auto catalog = parseProperties(cast(const(ubyte)[]) import("messages" ~ suffix ~ ".properties"), l.code);
            catalog.merge(parseProperties(cast(const(ubyte)[]) import("ui" ~ suffix ~ ".properties"), l.code),
                I18nMergeMode.keepExisting);
            catalogs[l.code] = catalog;
            codes ~= l.code;
        }}
    }

    /// True if the key exists in the language or in the English fallback.
    bool has(string language, string key) const {
        return translated(language, key) || catalogs[fallback].has(key);
    }

    /// True if the language itself has the key (no fallback).
    bool translated(string language, string key) const {
        auto c = language in catalogs;
        return c !is null && c.has(key);
    }

    /// Like text, but returns `otherwise` (instead of the key) when no catalog has the key.
    string textOr(string language, string key, string otherwise, const(string)[] args = null) const {
        return has(language, key) ? text(language, key, args) : otherwise;
    }

    const(string)[] languages() const {
        return codes;
    }

    /// Picks the best supported language of an Accept-Language header (or a single tag). Quality values
    /// are honoured; among equal ones the first wins. English when nothing matches.
    string negotiate(string acceptLanguage) const {
        string best;
        double bestQuality = 0;
        foreach (part; acceptLanguage.splitter(',')) {
            immutable semi = part.indexOf(';');
            auto code = matchLanguage(semi < 0 ? part : part[0 .. semi]);
            if (!code.length) continue;
            immutable q = semi < 0 ? 1.0 : quality(part[semi + 1 .. $]);
            if (q > bestQuality) {
                best = code;
                bestQuality = q;
            }
        }
        return best.length ? best : fallback;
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

    private static double quality(string parameter) {
        auto p = parameter.strip;
        if (p.length < 3 || p[0 .. 2] != "q=") return 1.0;
        try return p[2 .. $].to!double;
        catch (ConvException) return 0;
    }
}

unittest {
    auto m = new MessageCatalogs;
    assert(m.languages.length == 30);
    assert(m.negotiate("de-DE,de;q=0.9,en;q=0.8") == "de");
    assert(m.negotiate("en;q=0.5, ja;q=0.9") == "ja");
    assert(m.negotiate("zh-CN, fr;q=0.4") == "fr");
    assert(m.negotiate("zh-CN") == "en" && m.negotiate("") == "en" && m.negotiate("de;q=x") == "en");
    assert(m.text("de", "error.notFound", ["missions", "M1"]) != m.text("en", "error.notFound", ["missions", "M1"]));
    assert(m.text("de", "unknown.key") == "unknown.key");
    assert(m.text("de", "entity.exercises.title") == "\u00dcbungen");
    assert(m.text("en", "password.rules", ["10"]).length > 10);
    assert(m.textOr("de", "field.unknownField", "Unknown Field") == "Unknown Field");
    // API messages are not overridden by UI texts.
    assert(m.text("en", "error.validation") == "The data is not valid. Please check the highlighted fields.");
    // Every language has its own API messages and UI texts.
    foreach (code; m.languages)
        assert(m.translated(code, "error.validation") && m.translated(code, "login.signIn"), code);
    assert(m.text("ja", "login.signIn") == "サインイン");
}
