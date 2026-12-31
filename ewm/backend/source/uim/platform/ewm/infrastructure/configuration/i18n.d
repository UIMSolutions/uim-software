/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.infrastructure.configuration.i18n;

import std.array : replace;
import std.conv : to;
import uim.i18n : I18nCatalog, parseProperties;
import uim.platform.ewm.domain.types.languages;

@safe:

/// Text catalogs in all supported languages, embedded at compile time:
/// backend messages (data/i18n/messages_<code>.properties) and the texts of the user interface, which the
/// server-rendered UI shares with the Fiori app (frontend/i18n/i18n_<code>.properties).
/// A catalog is parsed when its language is first used.
class MessageCatalogs {
    private I18nCatalog[string] messages;
    private I18nCatalog[string] interfaceTexts;

    /// Backend message with {0}, {1}, … replaced; falls back to English, then to the key.
    string text(string language, string key, const(string)[] args = null) {
        return resolve(messages, &messageSource, language, key, args);
    }

    /// User interface text with {0}, {1}, … replaced; falls back to English, then to the key.
    string label(string language, string key, const(string)[] args = null) {
        return resolve(interfaceTexts, &labelSource, language, key, args);
    }

    /// Text of the first user interface key that exists, otherwise `fallback`.
    string labelOr(string language, string fallback, const(string)[] keys...) {
        foreach (key; keys) {
            auto text = label(language, key);
            if (text != key) return text;
        }
        return fallback;
    }

    private static string resolve(ref I18nCatalog[string] cache, string function(string) pure @safe source,
            string language, string key, const(string)[] args) {
        string message = lookup(cache, source, language, key);
        if (!message.length && language != fallbackLanguage)
            message = lookup(cache, source, fallbackLanguage, key);
        if (!message.length) message = key;
        foreach (i, a; args)
            message = message.replace("{" ~ i.to!string ~ "}", a);
        return message;
    }

    private static string lookup(ref I18nCatalog[string] cache, string function(string) pure @safe source,
            string language, string key) {
        if (!isSupportedLanguage(language)) return "";
        auto catalog = language in cache;
        if (catalog is null) {
            cache[language] = parseProperties(cast(const(ubyte)[]) source(language), language == "cnr" ? "sr" : language);
            catalog = language in cache;
        }
        return catalog.get(key);
    }

    private static string messageSource(string language) pure {
        return embedded!"messages"(language);
    }

    private static string labelSource(string language) pure {
        return embedded!"i18n"(language);
    }

    private static string embedded(string bundle)(string language) pure {
        switch (language) {
        static foreach (l; supportedLanguages) {
        case l.code:
            static if (l.code == fallbackLanguage)
                return import(bundle ~ ".properties");
            else
                return import(bundle ~ "_" ~ l.code ~ ".properties");
        }
        default:
            return "";
        }
    }
}

unittest {
    auto m = new MessageCatalogs;
    assert(m.text("de", "error.notFound", ["releases", "R1"]) != m.text("en", "error.notFound", ["releases", "R1"]));
    assert(m.text("de", "unknown.key") == "unknown.key");
    assert(m.text("xx", "error.internal") == m.text("en", "error.internal"));
    assert(m.label("de", "common.save") == "Sichern" || m.label("de", "common.save") == "Speichern");
    assert(m.labelOr("de", "Fallback", "no.such.key", "field.name") == "Name");
    assert(m.labelOr("de", "Fallback", "no.such.key") == "Fallback");

    // Every language is embedded, parses and translates the basic texts.
    foreach (ref l; supportedLanguages) {
        assert(m.label(l.code, "login.signIn") != "login.signIn", l.code);
        if (l.code == fallbackLanguage) continue;
        assert(m.label(l.code, "login.signIn") != m.label("en", "login.signIn"), l.code);
        assert(m.text(l.code, "error.unauthenticated") != m.text("en", "error.unauthenticated"), l.code);
    }
}
