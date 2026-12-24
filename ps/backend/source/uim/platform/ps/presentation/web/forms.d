/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ps.presentation.web.forms;

import std.conv : ConvException, to;
import std.string : replace, strip;
import vibe.data.json : Json;
import vibe.inet.webform : FormFields;
import uim.platform.ps.presentation.web.models;

@safe:

/// Mapping between the entity metadata (application.dtos.metadata), HTML forms and the JSON payloads the use cases
/// accept. Wrong values are left to the use case, which reports them as field errors.

/// Prefix of the hidden inputs that carry the value the user saw. A field without one is not editable.
enum originalPrefix = "_was.";

string str(Json j, string key) @trusted {
    auto p = key in j;
    return p is null ? "" : jsonText(*p);
}

bool flag(Json j, string key) @trusted {
    auto p = key in j;
    return p !is null && p.type == Json.Type.bool_ && p.get!bool;
}

/// Value of a field for reading: enumerations translated, dates and numbers in the format of the language.
/// References are resolved by the caller.
string displayValue(ref WebPage page, Json field, string raw) {
    if (!raw.length) return "";
    immutable name = str(field, "name");
    switch (str(field, "type")) {
    case "enum": return page.value(str(field, "enum"), raw);
    case "boolean": return page.yesNo(raw == "true");
    case "date": return page.date(raw);
    case "datetime": return page.time(raw);
    case "integer", "number":
        double v;
        try v = raw.to!double;
        catch (ConvException) return raw;
        if (isAmount(name)) return page.amount(v);
        return name == "progress" || name == "budgetUsage" ? page.percent(v) : page.number(v);
    default: return raw;
    }
}

/// Fields of an object page: the ones users maintain, or the ones the system maintains.
/// `item` holds the values to show, `stored` the saved ones (Json.undefined for a new object).
FieldView[] buildFields(ref WebPage page, Json meta, Json item, Json stored, Option[][string] refOptions, bool system) @trusted {
    FieldView[] result;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system") != system) continue;
        FieldView v;
        v.name = str(f, "name");
        if (system && (v.name == "id" || v.name == "tenantId")) continue;
        v.label = page.field(v.name);
        v.type = str(f, "type");
        v.required = flag(f, "required");
        v.readonly = system;
        if ("min" in f) v.min = str(f, "min");
        if ("max" in f) v.max = str(f, "max");
        if ("length" in f) v.maxLength = str(f, "length");
        v.value = str(item, v.name);
        if (stored.type == Json.Type.object) v.original = str(stored, v.name);
        v.display = displayValue(page, f, v.value);
        v.hint = page.label("ui.hint." ~ v.name, "");
        if (v.type == "enum")
            foreach (e; f["values"].byValue)
                v.options ~= Option(e.get!string, page.value(str(f, "enum"), e.get!string));
        immutable refSet = str(f, "ref");
        if (refSet.length) {
            v.type = "ref";
            if (auto options = refSet in refOptions) v.options = *options;
            foreach (o; v.options)
                if (o.value == v.value) v.display = o.label;
            if (v.value.length) v.href = refSet ~ "/" ~ v.value;
        }
        result ~= v;
    }
    return result;
}

/// Payload of the form of a new object. Empty inputs are left out, so that defaults apply.
Json createPayload(Json meta, const ref FormFields form) @trusted {
    auto payload = Json.emptyObject;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system")) continue;
        immutable name = str(f, "name");
        if (str(f, "type") == "boolean")
            payload[name] = form.get(name, "") == "true";
        else {
            auto raw = normalized(form.get(name, ""));
            if (raw.length) payload[name] = typed(str(f, "type"), raw);
        }
    }
    return payload;
}

/// Payload of the form of an existing object: only what the user changed compared with the values they saw. What
/// somebody else changed in the meantime is not reverted, and read-only fields are never sent.
Json changePayload(Json meta, const ref FormFields form) @trusted {
    auto payload = Json.emptyObject;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system")) continue;
        immutable name = str(f, "name");
        immutable type = str(f, "type");
        auto was = (originalPrefix ~ name) in form;
        if (was is null) continue;
        if (type == "boolean") {
            immutable now = form.get(name, "") == "true";
            if (now != (*was == "true")) payload[name] = now;
            continue;
        }
        auto p = name in form;
        if (p is null) continue;
        auto raw = normalized(*p);
        if (raw == normalized(*was)) continue;
        immutable cleared = !raw.length && (type == "number" || type == "integer");
        payload[name] = cleared ? Json(0) : typed(type, raw);
    }
    return payload;
}

private string normalized(string s) {
    return s.replace("\r\n", "\n").strip;
}

private Json typed(string type, string raw) {
    try {
        if (type == "integer") return Json(raw.to!long);
        if (type == "number") return Json(raw.to!double);
    } catch (ConvException) {
        // rejected by the use case with a field error
    }
    return Json(raw);
}

unittest {
    import uim.platform.ps.application.dtos : entityMetadata, toJson;
    import uim.platform.ps.domain : NetworkActivity, Project;

    auto meta = entityMetadata!Project();
    FormFields form;
    form["projectDefinition"] = " P-1 ";
    form["name"] = "";
    form["budgetControlActive"] = "true";
    form["totalBudget"] = "9";                  // maintained by the system
    auto created = createPayload(meta, form);
    assert(created["projectDefinition"].get!string == "P-1" && created["budgetControlActive"].get!bool);
    assert(!("name" in created) && !("totalBudget" in created));

    // only real changes: line ends do not count, read-only fields (without an original) are ignored
    FormFields edit;
    edit["_was.name"] = "Hall";
    edit["name"] = "Hall 2";
    edit["_was.description"] = "a\nb";
    edit["description"] = "a\r\nb";
    edit["_was.companyCode"] = "1000";
    edit["companyCode"] = "";
    edit["currency"] = "USD";
    auto diff = changePayload(meta, edit);
    assert(diff.length == 2 && diff["name"].get!string == "Hall 2" && diff["companyCode"].get!string == "");
    // a checkbox that was not offered is not switched off; one that was is
    assert(!("budgetControlActive" in diff));
    edit["_was.budgetControlActive"] = "true";
    assert(changePayload(meta, edit)["budgetControlActive"].get!bool == false);

    auto activity = entityMetadata!NetworkActivity();
    FormFields work;
    work["_was.actualWork"] = "12.5";
    work["actualWork"] = "";
    assert(changePayload(activity, work)["actualWork"].to!double == 0);
    work["actualWork"] = "many";
    assert(changePayload(activity, work)["actualWork"].get!string == "many");

    // defaults of the domain are shown on a new object
    import uim.platform.ps.domain : WBSElement;
    WebPage page;
    WBSElement none;
    foreach (f; buildFields(page, entityMetadata!WBSElement(), toJson(none), Json.undefined, null, false))
        if (f.name == "isPlanningElement") assert(f.value == "true" && !f.readonly);
    page.lang = "de";
    Project p;
    p.totalBudget = 1234.5;
    p.plannedFinishDate = "2026-12-24";
    foreach (f; buildFields(page, meta, toJson(p), toJson(p), null, true))
        if (f.name == "totalBudget") assert(f.display == "1.234,50" && f.readonly);
    foreach (f; buildFields(page, meta, toJson(p), toJson(p), null, false))
        if (f.name == "plannedFinishDate") assert(f.display == "24.12.2026" && f.value == "2026-12-24" && f.original == f.value);
}
