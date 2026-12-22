/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.web.forms;

import std.conv : ConvException, to;
import std.string : replace, strip;
import vibe.data.json : Json;
import vibe.inet.webform : FormFields;
import uim.platform.asset_strategy_performance.application.dtos.metadata : objectLabel;
import uim.platform.asset_strategy_performance.presentation.web.models;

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
FieldView[] buildFields(Json meta, Json item, Option[][string] refOptions, bool system) @trusted {
    FieldView[] result;
    foreach (f; meta["fields"].byValue) {
        if (flag(f, "system") != system)
            continue;
        FieldView v;
        v.name = str(f, "name");
        v.label = humanize(v.name);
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
                v.values ~= e.get!string;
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
        auto raw = (*p).replace("\r\n", "\n").strip;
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

/// Fields of `payload` that differ from the stored object. Times are compared as the form shows them (to the
/// minute), so saving a form does not cut off the seconds.
Json changedFields(Json meta, Json payload, Json current) @trusted {
    auto result = Json.emptyObject;
    foreach (f; meta["fields"].byValue) {
        immutable name = str(f, "name");
        auto p = name in payload;
        if (p is null) continue;
        auto before = str(current, name), after = jsonText(*p);
        if (str(f, "type") == "datetime" && before.length >= 16 && after.length == 16) before = before[0 .. 16];
        if (before != after) result[name] = *p;
    }
    return result;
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

    auto stored = Json.emptyObject;
    stored["code"] = "1710";
    stored["name"] = "Hamburg";
    stored["capacity"] = 12.5;
    stored["active"] = true;
    auto diff = changedFields(meta, changed, stored);
    assert(diff.length == 1 && diff["name"].get!string == "");       // only the cleared name
    fields ~= field("at", "datetime");
    meta["fields"] = fields;
    auto time = Json.emptyObject;
    time["at"] = "2026-12-01T08:15";
    stored["at"] = "2026-12-01T08:15:42Z";
    assert(changedFields(meta, time, stored).length == 0);
    time["at"] = "2026-12-01T09:00";
    assert(changedFields(meta, time, stored).length == 1);

    form["capacity"] = "lots";
    assert(formPayload(meta, form, true)["capacity"].get!string == "lots");

    auto item = Json.emptyObject;
    item["id"] = "w-1";
    item["code"] = "1710";
    item["name"] = "Hamburg";
    assert(objectLabel(meta, item) == "1710 · Hamburg");

    auto fv = buildFields(meta, item, null, false);
    assert(fv.length == 5 && fv[0].name == "code" && fv[0].value == "1710" && fv[0].required);
    assert(buildFields(meta, item, null, true).length == 1);
}
