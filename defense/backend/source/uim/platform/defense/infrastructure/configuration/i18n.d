/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.configuration.i18n;

import std.algorithm.searching : startsWith;
import std.array : replace, split;
import std.conv : to;
import std.string : indexOf, strip, toLower;
import uim.i18n : I18nCatalog, I18nMergeMode, parseProperties;

@safe:

/// Message catalogs (English, German): localized API errors (messages*.properties) and the texts of the
/// server-rendered web UI (ui*.properties). The .properties files are embedded at compile time from data/i18n.
/// API messages win when a key exists in both.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;
    enum string fallback = "en";

    this() {
        catalogs["en"] = parseProperties(cast(const(ubyte)[]) import("messages.properties"), "en");
        catalogs["de"] = parseProperties(cast(const(ubyte)[]) import("messages_de.properties"), "de");
        catalogs["en"].merge(parseProperties(cast(const(ubyte)[]) import("ui.properties"), "en"), I18nMergeMode.keepExisting);
        catalogs["de"].merge(parseProperties(cast(const(ubyte)[]) import("ui_de.properties"), "de"), I18nMergeMode.keepExisting);
    }

    /// True if the key exists in the language or in the English fallback.
    bool has(string language, string key) const {
        if (auto c = language in catalogs)
            if (c.has(key)) return true;
        return catalogs[fallback].has(key);
    }

    /// Like text, but returns `otherwise` (instead of the key) when no catalog has the key.
    string textOr(string language, string key, string otherwise, const(string)[] args = null) const {
        return has(language, key) ? text(language, key, args) : otherwise;
    }

    string[] languages() const {
        return ["en", "de"];
    }

    /// Picks the best supported language of an Accept-Language header (or "sap-language" / "lang").
    string negotiate(string acceptLanguage) const {
        foreach (part; acceptLanguage.split(",")) {
            auto tag = part.strip;
            auto semi = tag.indexOf(';');
            if (semi >= 0) tag = tag[0 .. semi];
            tag = tag.toLower;
            foreach (lang; languages)
                if (tag.startsWith(lang)) return lang;
        }
        return fallback;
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
    assert(m.negotiate("fr-FR") == "en");
    assert(m.text("de", "error.notFound", ["missions", "M1"]) != m.text("en", "error.notFound", ["missions", "M1"]));
    assert(m.text("de", "unknown.key") == "unknown.key");
    assert(m.text("de", "entity.exercises.title") == "\u00dcbungen");
    assert(m.text("en", "password.rules", ["10"]).length > 10);
    assert(m.textOr("de", "field.unknownField", "Unknown Field") == "Unknown Field");
    // API messages are not overridden by UI texts.
    assert(m.text("en", "error.validation") == "The data is not valid. Please check the highlighted fields.");
}
