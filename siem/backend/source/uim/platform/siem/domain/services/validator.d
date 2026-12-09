/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.siem.domain.entities;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.exceptions;
import uim.platform.siem.domain.types;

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

    static if (is(T == Material)) {
        if (value.reorderPoint > 0 && value.safetyStock > value.reorderPoint)
            errors ~= FieldError("safetyStock", "validation.safetyStockAboveReorderPoint");
    }
    static if (is(T == PurchasingInfoRecord)) {
        if (value.netPrice <= 0)
            errors ~= FieldError("netPrice", "validation.positive");
    }
    static if (is(T == PurchaseRequisition)) {
        if (value.quantity <= 0)
            errors ~= FieldError("quantity", "validation.positive");
    }
    static if (is(T == PurchaseOrder)) {
        if (value.quantity <= 0)
            errors ~= FieldError("quantity", "validation.positive");
    }
    static if (is(T == GoodsReceipt)) {
        if (value.quantity <= 0)
            errors ~= FieldError("quantity", "validation.positive");
        if (value.status == GoodsReceiptStatus.reversed && value.reversalReason.strip.length == 0)
            errors ~= FieldError("reversalReason", "validation.reversalReasonRequired");
        if (value.postingDate.length && value.documentDate.length && value.postingDate < value.documentDate)
            errors ~= FieldError("postingDate", "validation.postingBeforeDocument");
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

/// Unix seconds of an ISO-8601 date-time: yyyy-mm-ddThh:mm[:ss[.fff]][Z|±hh:mm] (a space may replace the T).
/// Without a zone designator the value is taken as UTC. Returns long.min if the text is not a valid date-time.
long isoToUnix(string s) pure nothrow {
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
    Material m;
    auto errors = validateEntity(m);
    assert(errors.length == 2); // materialNumber, name (baseUnit has a default)
    m.materialNumber = "RM-1000";
    m.name = "Steel sheet";
    m.currency = "eur";
    m.reorderPoint = 10;
    m.safetyStock = 20;
    errors = validateEntity(m);
    assert(errors.length == 2 && errors[0].messageKey == "validation.code"
        && errors[1].messageKey == "validation.safetyStockAboveReorderPoint");
    m.currency = "EUR";
    m.safetyStock = 5;
    assert(validateEntity(m).length == 0);

    PurchaseOrder o;
    o.vendorId = "V-1";
    o.materialId = "MAT-1";
    o.plantId = "PL-1";
    o.deliveryDate = "2026-13-01";
    errors = validateEntity(o);
    assert(errors.length == 2 && errors[0].messageKey == "validation.date" && errors[1].messageKey == "validation.positive");

    GoodsReceipt r;
    r.purchaseOrderId = "PO-1";
    r.quantity = 5;
    r.status = GoodsReceiptStatus.reversed;
    r.documentDate = "2026-12-05";
    r.postingDate = "2026-12-04";
    errors = validateEntity(r);
    assert(errors.length == 2 && errors[0].field == "reversalReason" && errors[1].field == "postingDate");

    Vendor v;
    v.vendorNumber = "100001";
    v.name = "Acme";
    v.country = "DEU";
    assert(validateEntity(v)[0].messageKey == "validation.code");

    assert(isoToUnix("1970-01-01T00:00:00Z") == 0);
    assert(isoToUnix("1970-01-01T01:00") == 3600);
    assert(isoToUnix("2026-12-03T10:00:00.123+01:00") == isoToUnix("2026-12-03T09:00:00Z"));
    assert(isoToUnix("2000-03-01 00:00:00Z") == 951_868_800);
    assert(isoToUnix("2026-12-03T25:00") == long.min);
    assert(isoToUnix("2026-12-03") == long.min);
    assert(isIsoDate("2026-12-03") && !isIsoDate("2026-13-03"));
}
