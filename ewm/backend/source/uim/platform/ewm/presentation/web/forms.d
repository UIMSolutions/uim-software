/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.presentation.web.forms;

import std.conv : ConvException, to;
import std.string : strip;
import vibe.data.json : Json;
import vibe.inet.webform : FormFields;
import uim.platform.ewm.presentation.web.models;
import uim.platform.ewm.presentation.web.texts;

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

/// Input fields of an object page. `item` holds current values (or defaults for a new object);
/// `refOptions` the value helps per referenced entity set.
FieldView[] buildFields(Json meta, Json item, Option[][string] refOptions, bool system, Texts texts = Texts.init) @trusted {
    FieldView[] result;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system") != system)
            continue;
        FieldView v;
        v.name = str(f, "name");
        v.label = texts.field(str(meta, "entitySet"), v.name);
        v.type = str(f, "type");
        v.required = flag(f, "required");
        v.readonly = system;
        v.min = str(f, "min");
        v.max = str(f, "max");
        v.maxLength = str(f, "length");
        auto current = v.name in item;
        v.value = current !is null ? jsonText(*current) : str(f, "default");
        if (v.type == "enum")
            foreach (e; f["values"].byValue)
                v.options ~= Option(e.get!string, texts.enumValue(str(f, "enum"), e.get!string));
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
/// (e.g. the warehouse number), followed by its name or description when it has one.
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
    fields ~= field("code", "string", true, true);
    fields ~= field("name", "string", true, true);
    fields ~= field("capacity", "number");
    fields ~= field("active", "boolean");
    meta["fields"] = fields;

    FormFields form;
    form["code"] = " 1710 ";
    form["name"] = "";
    form["capacity"] = "12.5";
    form["active"] = "true";
    form["id"] = "forged";

    auto created = formPayload(meta, form, true);
    assert(created["code"].get!string == "1710");
    assert(!("name" in created));
    assert(created["capacity"].get!double == 12.5);
    assert(created["active"].get!bool);
    assert(!("id" in created));

    auto changed = formPayload(meta, form, false);
    assert(changed["name"].get!string == "");

    form["capacity"] = "lots";
    assert(formPayload(meta, form, true)["capacity"].get!string == "lots");

    auto item = Json.emptyObject;
    item["id"] = "w-1";
    item["code"] = "1710";
    item["name"] = "Hamburg";
    assert(objectLabel(meta, item) == "1710 · Hamburg");

    auto fv = buildFields(meta, item, null, false);
    assert(fv.length == 4 && fv[0].name == "code" && fv[0].value == "1710" && fv[0].required);
    assert(buildFields(meta, item, null, true).length == 1);
}
