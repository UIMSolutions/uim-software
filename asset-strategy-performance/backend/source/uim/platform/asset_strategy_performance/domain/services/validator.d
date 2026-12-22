/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.asset_strategy_performance.domain.entities;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.exceptions;
import uim.platform.asset_strategy_performance.domain.services.asp_engine : AspEngine;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Validates an entity against its field annotations and entity specific business rules.
/// Returns all violations instead of failing on the first one (Fiori shows them per field).
FieldError[] validateEntity(T)(const ref T value) if (isEntity!T) {
    FieldError[] errors;

    static foreach (name; FieldNameTuple!T) {{
        alias F = typeof(__traits(getMember, T, name));
        auto fieldValue = __traits(getMember, value, name);

        static if (hasUDA!(__traits(getMember, T, name), Required) && isSomeString!F) {
            if (fieldValue.strip.length == 0)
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
        static if (hasUDA!(__traits(getMember, T, name), DateTimeValue) && isSomeString!F
                && !hasUDA!(__traits(getMember, T, name), System)) {
            if (fieldValue.length > 0 && isoToUnix(fieldValue) == long.min)
                errors ~= FieldError(name, "validation.dateTime");
        }
    }}

    static if (is(T == Product)) {
        checkOrder(errors, value.validFrom, value.validTo, "validTo");
        if (value.gtin.length && !isGtin(value.gtin))
            errors ~= FieldError("gtin", "validation.gtin");
    }
    static if (is(T == BillOfMaterial))
        checkLines(errors, value.components, "components");
    static if (is(T == Recipe))
        checkLines(errors, value.ingredients, "ingredients");
    static if (is(T == Specification)) {
        double low, high;
        immutable hasLow = checkNumber(errors, value.lowerLimit, "lowerLimit", low);
        immutable hasHigh = checkNumber(errors, value.upperLimit, "upperLimit", high);
        if (hasLow && hasHigh && high < low)
            errors ~= FieldError("upperLimit", "validation.limits");
    }
    return errors;
}

private void checkOrder(ref FieldError[] errors, string from, string to, string field) {
    immutable a = isoToUnix(from), b = isoToUnix(to);
    if (a != long.min && b != long.min && b < a)
        errors ~= FieldError(field, "validation.endBeforeStart");
}

private void checkLines(ref FieldError[] errors, string text, string field) {
    string[] invalid;
    AspEngine.parseLines(text, invalid);
    foreach (entry; invalid)
        errors ~= FieldError(field, "validation.line", [entry]);
}

/// Optional decimal number. Returns true if a valid number was given.
private bool checkNumber(ref FieldError[] errors, string text, string field, out double value) {
    import std.conv : ConvException;
    import std.math : isFinite;

    if (!text.strip.length) return false;
    try {
        value = text.strip.to!double;
        if (value.isFinite) return true;
    } catch (ConvException) {
    }
    errors ~= FieldError(field, "validation.number");
    return false;
}

/// GTIN-8, -12, -13 or -14 with a valid check digit.
bool isGtin(string s) pure nothrow {
    if (!(s.length == 8 || s.length == 12 || s.length == 13 || s.length == 14))
        return false;
    foreach (c; s)
        if (!c.isDigit) return false;
    int sum;
    foreach (i; 0 .. s.length - 1) {
        immutable digit = s[s.length - 2 - i] - '0';
        sum += i % 2 == 0 ? digit * 3 : digit;
    }
    return (10 - sum % 10) % 10 == s[$ - 1] - '0';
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

/// Unix seconds of an ISO-8601 date-time: yyyy-mm-ddThh:mm[:ss[.fff]][Z|±hh:mm] (a space may replace the T).
/// Without a zone designator the value is taken as UTC, a plain date is midnight UTC.
/// Returns long.min if the text is not a valid date-time.
long isoToUnix(string s) pure nothrow {
    if (s.length == 10) s = s ~ "T00:00";
    if (s.length < 16 || !isIsoDate(s[0 .. 10]) || (s[10] != 'T' && s[10] != ' ') || s[13] != ':')
        return long.min;
    int num(size_t from, size_t len) {
        int v;
        foreach (c; s[from .. from + len]) {
            if (!c.isDigit) return -1;
            v = v * 10 + (c - '0');
        }
        return v;
    }
    immutable hour = num(11, 2), minute = num(14, 2);
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59)
        return long.min;
    size_t i = 16;
    int second;
    if (i < s.length && s[i] == ':') {
        if (s.length < i + 3) return long.min;
        second = num(i + 1, 2);
        if (second < 0 || second > 59) return long.min;
        i += 3;
        if (i < s.length && s[i] == '.') {
            i++;
            immutable from = i;
            while (i < s.length && s[i].isDigit) i++;
            if (i == from) return long.min;
        }
    }
    long offset;
    if (i < s.length) {
        if (s[i] == 'Z' && i + 1 == s.length) {
            i++;
        } else if ((s[i] == '+' || s[i] == '-') && s.length == i + 6 && s[i + 3] == ':') {
            immutable oh = num(i + 1, 2), om = num(i + 4, 2);
            if (oh < 0 || oh > 23 || om < 0 || om > 59) return long.min;
            offset = (oh * 60L + om) * 60 * (s[i] == '+' ? 1 : -1);
            i = s.length;
        } else {
            return long.min;
        }
    }
    // days from civil (Howard Hinnant)
    long y = num(0, 4);
    immutable m = num(5, 2), d = num(8, 2);
    y -= m <= 2;
    immutable era = (y >= 0 ? y : y - 399) / 400;
    immutable yoe = y - era * 400;
    immutable doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    immutable doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    immutable days = era * 146_097 + doe - 719_468;
    return days * 86_400 + hour * 3600L + minute * 60L + second - offset;
}

unittest {
    Product p;
    assert(validateEntity(p).length == 1); // name (base unit has a default)
    p.name = "E-Bike";
    p.validFrom = "2026-12-09";
    p.validTo = "2026-12-01";
    p.gtin = "4006381333931";
    auto errors = validateEntity(p);
    assert(errors.length == 1 && errors[0].messageKey == "validation.endBeforeStart");
    p.validTo = "";
    p.gtin = "4006381333932";
    assert(validateEntity(p)[0].messageKey == "validation.gtin");
    assert(isGtin("96385074") && !isGtin("1234"));

    BillOfMaterial b;
    b.name = "EBOM";
    b.productId = "PRD-1";
    b.components = "PRD-2:2, PRD-3:zero";
    errors = validateEntity(b);
    assert(errors.length == 1 && errors[0].args == ["PRD-3:zero"]);

    Specification s;
    s.name = "Tensile strength";
    s.productId = "PRD-1";
    s.property = "Rm";
    s.lowerLimit = "500";
    s.upperLimit = "450";
    assert(validateEntity(s)[0].messageKey == "validation.limits");
    s.upperLimit = "high";
    assert(validateEntity(s)[0].messageKey == "validation.number");

    Recipe r;
    r.name = "Base coat";
    r.productId = "PRD-1";
    r.yieldValue = -1;
    assert(validateEntity(r)[0].messageKey == "validation.range");

    assert(isoToUnix("1970-01-01T00:00:00Z") == 0);
    assert(isoToUnix("1970-01-01T01:00") == 3600);
    assert(isoToUnix("2026-12-03T10:00:00.123+01:00") == isoToUnix("2026-12-03T09:00:00Z"));
    assert(isoToUnix("2000-03-01 00:00:00Z") == 951_868_800);
    assert(isoToUnix("2026-12-03T25:00") == long.min);
    assert(isoToUnix("2026-12-03") == isoToUnix("2026-12-03T00:00:00Z"));
    assert(isIsoDate("2026-12-03") && !isIsoDate("2026-13-03"));
}
