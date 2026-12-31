module uim.platform.cve.presentation.web.form_mapper;

import std.string : chomp, strip;
import std.traits : FieldNameTuple;
import std.utf : validate;
import vibe.inet.webform : FormFields;
import uim.platform.cve.domain;
import uim.platform.cve.presentation.web.models;

@safe:

/// Copies the values of the shown fields into the record. Fields that are read-only or not shown are ignored, so
/// a request can never set derived or administrative fields.
void readInto(T)(ref FormFields form, const Field[] fields, ref T record) {
    Checks c;
    static foreach (name; FieldNameTuple!T) {{
        enum key = name.chomp("_");
        alias F = typeof(__traits(getMember, T.init, name));
        foreach (f; fields) if (f.name == key && !f.readOnly) {
            immutable text = formText(form, key);
            static if (is(F == enum)) {
                F value;
                immutable ok = tryParse(text, value);
                if (ok) __traits(getMember, record, name) = value;
                c.that(ok, key, "errorValue");
            } else static if (is(F == string)) __traits(getMember, record, name) = text;
            else static if (is(F == bool)) __traits(getMember, record, name) = text.length > 0;
            else static if (is(F == Scope[])) {
                Scope[] rights;
                foreach (v; form.getAll(key)) {
                    Scope s;
                    if (tryParse(v, s)) rights ~= s;
                    else c.that(false, key, "errorValue");
                }
                __traits(getMember, record, name) = rights;
            }
        }
    }}
    c.enforce();
}

/// Trimmed value of a field; "" when it is missing. Broken UTF-8 is an error.
string formText(ref FormFields form, string name) {
    auto text = form.get(name, "");
    try validate(text);
    catch (Exception) throw invalid(FieldError(name, "errorValue"));
    return text.strip;
}

/// Shows the values of a record in the fields.
void showRecord(T)(ref Field[] fields, const T record) {
    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T.init, name));
        foreach (ref f; fields) if (f.name == name.chomp("_")) {
            static if (is(F == enum)) f.show([code(__traits(getMember, record, name))]);
            else static if (is(F == string)) f.show([__traits(getMember, record, name)]);
            else static if (is(F == bool)) f.show([__traits(getMember, record, name) ? "true" : ""]);
            else static if (is(F == Scope[])) {
                string[] values;
                foreach (s; __traits(getMember, record, name)) values ~= code(s);
                f.show(values);
            }
        }
    }}
}

/// Shows what was sent again, with the errors at their fields. Passwords have to be repeated.
void showInput(ref Field[] fields, ref FormFields form, const CveException e, const Page page) {
    foreach (ref f; fields) {
        if (!f.readOnly && f.type != "password") {
            string[] values;
            foreach (v; form.getAll(f.name)) {
                try validate(v); catch (Exception) continue;
                values ~= v;
            }
            f.show(values);
        }
        foreach (x; e.fields) if (x.field == f.name) f.error = page.t(x.messageKey);
    }
}

private void show(ref Field f, const string[] values) {
    import std.algorithm.searching : canFind;
    f.value = values.length ? values[0] : "";
    foreach (ref o; f.options) o.selected = values.canFind(o.value);
}
