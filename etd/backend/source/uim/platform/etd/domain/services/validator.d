/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.services.validator;

import std.algorithm.searching : all, startsWith;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.etd.domain.entities;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.exceptions;
import uim.platform.etd.domain.types;

@safe:

/// Validates an entity against its field annotations and entity specific business rules.
/// Returns all violations instead of failing on the first one (Fiori shows them per field).
FieldError[] validateEntity(T)(const ref T value) if (isEntity!T) {
    FieldError[] errors;

    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        auto fieldValue = __traits(getMember, value, name);

        static if (hasUDA!(__traits(getMember, T, name), Required) && isSomeString!F) {
            if (fieldValue.length == 0)
                errors ~= FieldError(name, "validation.required");
        }
        static if (hasUDA!(__traits(getMember, T, name), Range) && isNumeric!F) {
            enum range = getUDAs!(__traits(getMember, T, name), Range)[0];
            if (fieldValue < range.min || fieldValue > range.max)
                errors ~= FieldError(name, "validation.range", [range.min.to!string, range.max.to!string]);
        }
        static if (hasUDA!(__traits(getMember, T, name), Code) && isSomeString!F) {
            enum len = getUDAs!(__traits(getMember, T, name), Code)[0].length;
            if (fieldValue.length > 0 && (fieldValue.length != len || !fieldValue.all!isUpper))
                errors ~= FieldError(name, "validation.code", [len.to!string]);
        }
        static if (hasUDA!(__traits(getMember, T, name), DateValue) && isSomeString!F) {
            if (fieldValue.length > 0 && !isIsoDate(fieldValue))
                errors ~= FieldError(name, "validation.date");
        }
    }}

    // Entity specific rules
    static if (is(T == ThreatIndicator)) {
        if (value.indicatorType == IndicatorType.ip && value.value.length && !isIpAddress(value.value))
            errors ~= FieldError("value", "validation.ipAddress");
        if (value.indicatorType == IndicatorType.url && value.value.length
                && !(value.value.startsWith("https://") || value.value.startsWith("http://")))
            errors ~= FieldError("value", "validation.url");
    }
    static if (is(T == Incident)) {
        if (value.containedAt.length && value.detectedAt.length && value.containedAt < value.detectedAt)
            errors ~= FieldError("containedAt", "validation.endBeforeStart");
    }
    return errors;
}

/// Throws a ValidationException if the entity is invalid.
void ensureValid(T)(const ref T value) if (isEntity!T) {
    auto errors = validateEntity(value);
    if (errors.length)
        throw new ValidationException(errors);
}

/// yyyy-mm-dd with plausible month/day.
bool isIsoDate(string s) pure nothrow {
    if (s.length != 10 || s[4] != '-' || s[7] != '-')
        return false;
    foreach (i, c; s)
        if (i != 4 && i != 7 && !c.isDigit)
            return false;
    immutable month = (s[5] - '0') * 10 + (s[6] - '0');
    immutable day = (s[8] - '0') * 10 + (s[9] - '0');
    return month >= 1 && month <= 12 && day >= 1 && day <= 31;
}

/// IPv4 dotted quad or IPv6 (hex groups separated by colons), optional CIDR suffix.
bool isIpAddress(string s) pure {
    import std.algorithm.searching : canFind;
    import std.array : split;
    import std.ascii : isHexDigit;
    auto parts = s.split("/");
    if (parts.length > 2) return false;
    auto addr = parts[0];
    if (addr.canFind(':')) {
        foreach (c; addr) if (!(c.isHexDigit || c == ':')) return false;
        return addr.length >= 2;
    }
    auto octets = addr.split(".");
    if (octets.length != 4) return false;
    foreach (o; octets) {
        if (o.length == 0 || o.length > 3 || !o.all!isDigit) return false;
        if (o.to!int > 255) return false;
    }
    return true;
}

unittest {
    DetectionRule rule;
    auto errors = validateEntity(rule);
    assert(errors.length == 2); // name + eventType
    rule.name = "Brute force";
    rule.eventType = "logon.failed";
    rule.threshold = 0;
    errors = validateEntity(rule);
    assert(errors.length == 1 && errors[0].field == "threshold");

    ThreatIndicator ioc;
    ioc.value = "300.1.1.1";
    assert(validateEntity(ioc).length == 1);
    ioc.value = "198.51.100.0/24";
    assert(validateEntity(ioc).length == 0);
    ioc.confidence = 101;
    assert(validateEntity(ioc).length == 1);

    ThreatIndicator url;
    url.indicatorType = IndicatorType.url;
    url.value = "ftp://evil";
    assert(validateEntity(url)[0].messageKey == "validation.url");

    assert(isIpAddress("2001:db8::1"));
    assert(isIsoDate("2026-12-03"));
    assert(!isIsoDate("2026-13-03"));
    assert(!isIsoDate("03.12.2026"));
}
