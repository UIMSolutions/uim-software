/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import neko.services.mes.domain.entities;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.exceptions;
import neko.services.mes.domain.types;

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

    static if (is(T == ProductionOrder)) {
        if (value.plannedQuantity <= 0)
            errors ~= FieldError("plannedQuantity", "validation.positive");
        if (value.plannedStart.length && value.plannedEnd.length && value.plannedEnd < value.plannedStart)
            errors ~= FieldError("plannedEnd", "validation.endBeforeStart");
        if (value.status == OrderStatus.onHold && value.holdReason.strip.length == 0)
            errors ~= FieldError("holdReason", "validation.holdReasonRequired");
    }
    static if (is(T == Operation)) {
        if (value.operationNumber.length && !isOperationNumber(value.operationNumber))
            errors ~= FieldError("operationNumber", "validation.operationNumber");
        if (value.status == OperationStatus.onHold && value.holdReason.strip.length == 0)
            errors ~= FieldError("holdReason", "validation.holdReasonRequired");
    }
    static if (is(T == ProductionConfirmation)) {
        if (value.yieldQuantity <= 0 && value.scrapQuantity <= 0)
            errors ~= FieldError("yieldQuantity", "validation.emptyConfirmation");
        if (value.scrapQuantity > 0 && value.scrapReason.strip.length == 0)
            errors ~= FieldError("scrapReason", "validation.scrapReasonRequired");
        if (value.status == ConfirmationStatus.reversed && value.reversalReason.strip.length == 0)
            errors ~= FieldError("reversalReason", "validation.reversalReasonRequired");
    }
    static if (is(T == MaterialConsumption)) {
        if (value.quantity <= 0)
            errors ~= FieldError("quantity", "validation.positive");
        if (value.status == ConsumptionStatus.reversed && value.reversalReason.strip.length == 0)
            errors ~= FieldError("reversalReason", "validation.reversalReasonRequired");
    }
    static if (is(T == Batch)) {
        if (value.manufactureDate.length && value.expiryDate.length && value.expiryDate < value.manufactureDate)
            errors ~= FieldError("expiryDate", "validation.endBeforeStart");
        if (value.status == BatchStatus.blocked && value.blockReason.strip.length == 0)
            errors ~= FieldError("blockReason", "validation.blockReasonRequired");
    }
    static if (is(T == QualityInspection)) {
        if (value.upperLimit < value.lowerLimit)
            errors ~= FieldError("upperLimit", "validation.limits");
        if (value.status == InspectionStatus.accepted && !value.withinTolerance && value.deviationReason.strip.length == 0)
            errors ~= FieldError("deviationReason", "validation.deviationReasonRequired");
    }
    static if (is(T == Nonconformance)) {
        if ((value.status == NonconformanceStatus.dispositioned || value.status == NonconformanceStatus.closed)
                && value.disposition == Disposition.none)
            errors ~= FieldError("disposition", "validation.dispositionRequired");
        if (value.status == NonconformanceStatus.closed && value.severity != Severity.minor
                && value.rootCause.strip.length == 0)
            errors ~= FieldError("rootCause", "validation.rootCauseRequired");
    }
    static if (is(T == DowntimeEvent)) {
        if (value.status == DowntimeStatus.closed && value.endedAt.length == 0)
            errors ~= FieldError("endedAt", "validation.required");
        immutable start = isoToUnix(value.startedAt), end = isoToUnix(value.endedAt);
        if (start != long.min && end != long.min && end < start)
            errors ~= FieldError("endedAt", "validation.endBeforeStart");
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

/// Operation number: four digits ("0010").
bool isOperationNumber(string s) pure nothrow {
    if (s.length != 4) return false;
    foreach (char ch; s)
        if (ch < '0' || ch > '9') return false;
    return true;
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
    ProductionOrder order;
    auto errors = validateEntity(order);
    assert(errors.length == 3); // orderNumber, materialId, plannedQuantity
    order.orderNumber = "1000123";
    order.materialId = "MAT-1";
    order.plannedQuantity = 100;
    order.plannedStart = "2026-12-05";
    order.plannedEnd = "2026-12-04";
    order.status = OrderStatus.onHold;
    errors = validateEntity(order);
    assert(errors.length == 2 && errors[0].messageKey == "validation.endBeforeStart"
        && errors[1].messageKey == "validation.holdReasonRequired");
    order.plannedEnd = "2026-12-06";
    order.holdReason = "material shortage";
    assert(validateEntity(order).length == 0);

    Operation op;
    op.productionOrderId = "PO-1";
    op.operationNumber = "10";
    op.name = "Assembly";
    op.workCenterId = "WC-1";
    assert(validateEntity(op)[0].messageKey == "validation.operationNumber");
    op.operationNumber = "0010";
    assert(validateEntity(op).length == 0);

    ProductionConfirmation c;
    c.operationId = "OP-1";
    assert(validateEntity(c)[0].messageKey == "validation.emptyConfirmation");
    c.scrapQuantity = 2;
    assert(validateEntity(c)[0].messageKey == "validation.scrapReasonRequired");
    c.scrapReason = "burr";
    c.status = ConfirmationStatus.reversed;
    assert(validateEntity(c)[0].messageKey == "validation.reversalReasonRequired");

    QualityInspection qi;
    qi.characteristic = "Torque";
    qi.lowerLimit = 10;
    qi.upperLimit = 5;
    qi.status = InspectionStatus.accepted;
    errors = validateEntity(qi);
    assert(errors.length == 2 && errors[0].field == "upperLimit" && errors[1].field == "deviationReason");

    Nonconformance nc;
    nc.title = "Scratch on housing";
    nc.severity = Severity.major;
    nc.status = NonconformanceStatus.closed;
    errors = validateEntity(nc);
    assert(errors.length == 2 && errors[0].field == "disposition" && errors[1].field == "rootCause");

    DowntimeEvent dt;
    dt.workCenterId = "WC-1";
    dt.startedAt = "2026-12-03T10:00:00Z";
    dt.endedAt = "2026-12-03T09:00";
    assert(validateEntity(dt)[0].messageKey == "validation.endBeforeStart");
    dt.endedAt = "yesterday";
    assert(validateEntity(dt)[0].messageKey == "validation.dateTime");

    Batch b;
    b.batchNumber = "B1";
    b.materialId = "MAT-1";
    b.status = BatchStatus.blocked;
    assert(validateEntity(b)[0].field == "blockReason");

    assert(isoToUnix("1970-01-01T00:00:00Z") == 0);
    assert(isoToUnix("1970-01-01T01:00") == 3600);
    assert(isoToUnix("2026-12-03T10:00:00.123+01:00") == isoToUnix("2026-12-03T09:00:00Z"));
    assert(isoToUnix("2000-03-01 00:00:00Z") == 951_868_800);
    assert(isoToUnix("2026-12-03T25:00") == long.min);
    assert(isoToUnix("2026-12-03") == long.min);
    assert(isIsoDate("2026-12-03") && !isIsoDate("2026-13-03"));
    assert(isOperationNumber("0020") && !isOperationNumber("020A"));
}
