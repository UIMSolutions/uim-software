/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.web.texts;

import uim.platform.ewm.infrastructure.configuration.i18n : MessageCatalogs;
import uim.platform.ewm.presentation.web.models : humanize;

@safe:

/// Texts of the web UI in one language. The keys are those of the Fiori app (frontend/i18n), so both user
/// interfaces show the same terms; names without a text fall back to a readable form of the identifier.
struct Texts {
    private MessageCatalogs catalogs;
    string lang = "en";

    this(MessageCatalogs catalogs, string lang) {
        this.catalogs = catalogs;
        this.lang = lang;
    }

    string t(string key, string[] args...) {
        return catalogs is null ? key : catalogs.label(lang, key, args);
    }

    /// Label of a field: field.<set>.<name> (entity specific) before field.<name>.
    string field(string entitySet, string name) {
        return catalogs is null ? humanize(name)
            : catalogs.labelOr(lang, humanize(name), "field." ~ entitySet ~ "." ~ name, "field." ~ name);
    }

    string enumValue(string enumName, string value) {
        if (!value.length) return "";
        return catalogs is null ? humanize(value)
            : catalogs.labelOr(lang, humanize(value), "enum." ~ enumName ~ "." ~ value);
    }

    string entities(string entitySet) {
        return t("entity." ~ entitySet ~ ".title");
    }

    string entity(string entitySet) {
        return t("entity." ~ entitySet ~ ".singular");
    }
}
