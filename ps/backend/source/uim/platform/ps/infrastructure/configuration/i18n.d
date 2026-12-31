/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.infrastructure.configuration.i18n;

import std.algorithm.searching : startsWith;
import std.array : replace, split;
import std.conv : to;
import std.string : indexOf, strip, toLower;
import uim.i18n : I18nCatalog, I18nMergeMode, parseProperties;

@safe:

/// Message catalogs (English, German), embedded at compile time. Three sets make up the catalog of a language:
/// API errors and notifications (data/i18n/messages*), the labels shared with the Fiori app (frontend/i18n/i18n_*)
/// and the texts used only by the web interface (data/i18n/ui*). No key exists in two sets.
class MessageCatalogs {
    private I18nCatalog[string] catalogs;
    enum string fallback_ = "en";

    this() {
        catalogs["en"] = catalog("en", import("messages.properties"), import("i18n_en.properties"), import("ui.properties"));
        catalogs["de"] = catalog("de", import("messages_de.properties"), import("i18n_de.properties"), import("ui_de.properties"));
    }

    private static I18nCatalog catalog(string language, string[] sets...) {
        auto result = parseProperties(cast(const(ubyte)[]) sets[0], language);
        foreach (text; sets[1 .. $])
            result.merge(parseProperties(cast(const(ubyte)[]) text, language), I18nMergeMode.keepExisting);
        return result;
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
        return fallback_;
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
    assert(m.negotiate("fr-FR") == "en");
    assert(m.text("de", "error.notFound", ["projects", "P1"]) != m.text("en", "error.notFound", ["projects", "P1"]));
    assert(m.text("de", "unknown.key") == "unknown.key");
    assert(m.textOr("de", "field.unknownField", "Unknown Field") == "Unknown Field");
    assert(m.text("de", "ui.theme.dark") == "Dunkel" && m.text("en", "enum.ProjectStatus.released") == "Released");
    assert(m.text("en", "search.none", ["x"]) == "No results for “x”.");       // escapes of the Fiori bundles
}

version (unittest) private string[] keysOf(string text) {
    import std.string : lineSplitter;

    string[] result;
    foreach (line; text.lineSplitter) {
        immutable i = line.indexOf('=');
        if (i > 0 && line[0] != '#') result ~= line[0 .. i];
    }
    return result;
}

// Both languages hold the same keys, and no key exists twice in the three sets
unittest {
    import std.algorithm.sorting : sort;
    import std.array : array;

    auto en = [keysOf(import("messages.properties")), keysOf(import("i18n_en.properties")), keysOf(import("ui.properties"))];
    auto de = [keysOf(import("messages_de.properties")), keysOf(import("i18n_de.properties")), keysOf(import("ui_de.properties"))];
    bool[string] seen;
    foreach (i, set; en) {
        assert(set.dup.sort.array == de[i].sort.array);
        foreach (key; set) {
            assert(key !in seen, "duplicate key " ~ key);
            seen[key] = true;
        }
    }
}

// Every key named in a template exists
unittest {
    import std.regex : matchAll, regex;

    bool[string] known;
    foreach (set; [import("messages.properties"), import("i18n_en.properties"), import("ui.properties")])
        foreach (key; keysOf(set)) known[key] = true;
    size_t found;
    static foreach (name; ["layout", "login", "error", "dashboard", "list", "list_rows", "form", "project_structure",
            "project_costs", "search", "notifications", "help", "profile", "settings"])
        foreach (m; matchAll(import(name ~ ".dt"), regex(`page\.(t|field)\("([A-Za-z.]+)"(?! ~)`))) {
            immutable key = m[1] == "field" ? "field." ~ m[2] : m[2];
            assert(key in known, name ~ ".dt: " ~ key);
            found++;
        }
    assert(found > 60);
}
