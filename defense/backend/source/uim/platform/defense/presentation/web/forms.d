/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.presentation.web.forms;

import std.conv : ConvException, to;
import std.string : strip;
import vibe.data.json : Json;
import vibe.inet.webform : FormFields;
import uim.platform.defense.presentation.web.models;

@safe:

/// Mapping between the self-describing entity metadata (application.dtos.metadata), HTML forms
/// and the JSON payloads the use cases accept. Type conversion errors are left to the use case,
/// which reports them as localized field errors.

private string str(Json j, string key) @trusted {
    auto p = key in j;
    return p is null ? "" : jsonText(*p);
}

private bool flag(Json j, string key) @trusted {
    auto p = key in j;
    return p !is null && p.type == Json.Type.bool_ && p.get!bool;
}

/// Input fields of an object page with translated labels and enum values. `item` holds current
/// values (or defaults for a new object); `refOptions` the value helps per referenced entity set.
FieldView[] buildFields(Json meta, Json item, Option[][string] refOptions, bool system, const ref Translator t) @trusted {
    FieldView[] result;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system") != system)
            continue;
        FieldView v;
        v.name = str(f, "name");
        v.label = t.field(v.name);
        v.type = str(f, "type");
        v.required = flag(f, "required");
        v.readonly = system;
        v.min = str(f, "min");
        v.max = str(f, "max");
        v.maxLength = str(f, "length");
        auto current = v.name in item;
        v.value = current !is null ? jsonText(*current) : str(f, "default");
        v.display = v.value;
        if (v.type == "enum") {
            auto enumName = str(f, "enum");
            foreach (e; f["values"].byValue) {
                auto label = t.enumValue(enumName, e.get!string);
                v.options ~= Option(e.get!string, label);
                if (e.get!string == v.value) v.display = label;
            }
        } else if (v.type == "datetime") {
            v.display = formatDateTime(v.value);
        }
        auto refSet = str(f, "ref");
        if (refSet.length) {
            v.type = "ref";
            if (auto opts = refSet in refOptions)
                v.options = *opts;
        }
        result ~= v;
    }
    return result;
}

/// JSON payload of a submitted form. For a new object, empty optional inputs are left out so
/// that domain defaults apply; on change they are sent, so values can be cleared.
Json formPayload(Json meta, const ref FormFields form, bool isNew) @trusted {
    auto payload = Json.emptyObject;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system"))
            continue;
        immutable name = str(f, "name");
        immutable type = str(f, "type");
        if (type == "boolean") {
            payload[name] = form.get(name, "") == "true";
            continue;
        }
        auto p = name in form;
        if (p is null)
            continue;
        auto raw = (*p).strip;
        switch (type) {
        case "integer":
            if (!raw.length) continue;
            try payload[name] = raw.to!long;
            catch (ConvException) payload[name] = raw;   // rejected by validation with a field error
            break;
        case "number":
            if (!raw.length) continue;
            try payload[name] = raw.to!double;
            catch (ConvException) payload[name] = raw;
            break;
        default:
            if (!raw.length && isNew) continue;
            payload[name] = raw;
        }
    }
    return payload;
}

/// Label of an object in value helps and reference columns: its first mandatory column
/// (e.g. the reference or code), followed by its name when it has one.
string objectLabel(Json meta, Json item) @trusted {
    string primary;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "required") && flag(f, "column") && !flag(f, "system") && str(f, "type") == "string"
                && !("ref" in f)) {
            primary = str(item, str(f, "name"));
            if (primary.length) break;
        }
    }
    string secondary;
    foreach (key; ["name", "description"])
        if (key in item) {
            secondary = str(item, key);
            if (secondary.length) break;
        }
    if (!primary.length) primary = str(item, "id");
    if (secondary.length && secondary != primary && secondary.length <= 60)
        return primary ~ " · " ~ secondary;
    return primary;
}

unittest {
    auto meta = Json.emptyObject;
    auto fields = Json.emptyArray;
    Json field(string name, string type, bool required = false, bool column = false, bool system = false) {
        auto f = Json.emptyObject;
        f["name"] = name;
        f["type"] = type;
        f["required"] = required;
        f["column"] = column;
        f["system"] = system;
        return f;
    }
    fields ~= field("id", "string", false, false, true);
    fields ~= field("reference", "string", true, true);
    fields ~= field("name", "string", true, true);
    fields ~= field("personnelStrength", "integer");
    fields ~= field("relocationRequired", "boolean");
    auto status = field("status", "enum", false, true);
    status["enum"] = "MissionStatus";
    status["values"] = Json([Json("planned"), Json("inOperation")]);
    fields ~= status;
    meta["fields"] = fields;

    FormFields form;
    form["reference"] = " M-1 ";
    form["name"] = "";
    form["personnelStrength"] = "120";
    form["relocationRequired"] = "true";
    form["id"] = "forged";

    auto created = formPayload(meta, form, true);
    assert(created["reference"].get!string == "M-1");
    assert(!("name" in created));
    assert(created["personnelStrength"].get!long == 120);
    assert(created["relocationRequired"].get!bool);
    assert(!("id" in created));

    auto changed = formPayload(meta, form, false);
    assert(changed["name"].get!string == "");

    form["personnelStrength"] = "many";
    assert(formPayload(meta, form, true)["personnelStrength"].get!string == "many");

    auto item = Json.emptyObject;
    item["id"] = "m-1";
    item["reference"] = "M-1";
    item["name"] = "Northern Shield";
    item["status"] = "inOperation";
    assert(objectLabel(meta, item) == "M-1 · Northern Shield");

    import uim.platform.defense.infrastructure.configuration.i18n : MessageCatalogs;
    auto t = Translator(new MessageCatalogs, "de");
    auto fv = buildFields(meta, item, null, false, t);
    assert(fv.length == 5 && fv[0].name == "reference" && fv[0].value == "M-1" && fv[0].required);
    assert(fv[4].display == "Im Einsatz" && fv[4].options.length == 2 && fv[4].options[0].label == "Geplant");
    assert(buildFields(meta, item, null, true, t).length == 1);
}
