/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.services.validator;

import std.algorithm.searching : all, canFind;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : representation, strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.bw.domain.entities;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.exceptions;
import uim.platform.bw.domain.types;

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

    static if (isWarehouseObject!T) {
        if (value.technicalName.length && !isBwTechnicalName(value.technicalName))
            errors ~= FieldError("technicalName", "validation.technicalName");
    }
    static if (is(T == InfoObject)) {
        immutable keyFigure = value.infoObjectType == InfoObjectType.keyFigure;
        with (BwDataType) {
            immutable numeric = [curr, quan, dec, int4, fltp].canFind(value.dataType);
            if (keyFigure && !numeric)
                errors ~= FieldError("dataType", "validation.keyFigureType");
            if (!keyFigure && numeric)
                errors ~= FieldError("dataType", "validation.characteristicType");
            if ((value.dataType == character || value.dataType == numc) && (value.length < 1 || value.length > 250))
                errors ~= FieldError("length", "validation.range", ["1", "250"]);
            if (keyFigure && (value.dataType == curr || value.dataType == quan) && !value.unitInfoObjectId.length)
                errors ~= FieldError("unitInfoObjectId", "validation.unitRequired");
            if (value.decimals > 0 && ![curr, quan, dec, fltp].canFind(value.dataType))
                errors ~= FieldError("decimals", "validation.decimalsNotAllowed");
        }
        if (value.infoObjectType != InfoObjectType.characteristic && (value.hasMasterData || value.hasHierarchies))
            errors ~= FieldError(value.hasMasterData ? "hasMasterData" : "hasHierarchies", "validation.characteristicOnly");
    }
    static if (is(T == Hierarchy) || is(T == AnalysisAuthorization)) {
        if (value.validFrom.length && value.validTo.length && value.validTo < value.validFrom)
            errors ~= FieldError("validTo", "validation.validToBeforeFrom");
    }
    static if (is(T == AnalysisAuthorization)) {
        final switch (value.operator) {
        case AuthOperator.between:
            if (!value.highValue.strip.length)
                errors ~= FieldError("highValue", "validation.required");
            else if (value.lowValue.length && value.highValue < value.lowValue)
                errors ~= FieldError("highValue", "validation.highBelowLow");
            goto case AuthOperator.equals;
        case AuthOperator.equals, AuthOperator.pattern:
            if (!value.lowValue.strip.length)
                errors ~= FieldError("lowValue", "validation.required");
            break;
        case AuthOperator.all:
            break;
        }
    }
    static if (is(T == ProcessChain)) {
        if (value.schedule != ScheduleType.manual && !isClockTime(value.startTime))
            errors ~= FieldError("startTime", "validation.clockTime");
        if (value.status == ObjectStatus.active && !value.steps.length)
            errors ~= FieldError("steps", "validation.stepsRequired");
    }
    static if (is(T == PlanningObject)) {
        if (value.planningType != PlanningType.planningFunction && value.functionType != PlanningFunctionType.none)
            errors ~= FieldError("functionType", "validation.functionOnly");
        if (value.planningType == PlanningType.planningFunction && value.functionType == PlanningFunctionType.none)
            errors ~= FieldError("functionType", "validation.required");
        if (value.planningType == PlanningType.aggregationLevel && !value.providerId.length)
            errors ~= FieldError("providerId", "validation.required");
        if ([PlanningType.planningFunction, PlanningType.planningSequence, PlanningType.dataSlice].canFind(value.planningType)
                && !value.parentId.length)
            errors ~= FieldError("parentId", "validation.required");
        if (value.locked && value.planningType != PlanningType.dataSlice)
            errors ~= FieldError("locked", "validation.dataSliceOnly");
    }
    static if (is(T == ApiDefinition)) {
        if (value.path.length && (value.path[0] != '/' || value.path.canFind(' ')))
            errors ~= FieldError("path", "validation.apiPath");
        if (!value.queryId.length && !value.providerId.length)
            errors ~= FieldError("queryId", "validation.apiSourceRequired");
    }
    static if (is(T == DataFlow)) {
        if (!value.sourceId.length && !value.targetId.length)
            errors ~= FieldError("sourceId", "validation.flowEndRequired");
    }
    static if (is(T == OpenHubDestination)) {
        if (!value.sourceProviderId.length && !value.sourceAdsoId.length)
            errors ~= FieldError("sourceProviderId", "validation.openHubSourceRequired");
    }
    static if (is(T == RunLog)) {
        if (value.startedAt.length && value.finishedAt.length && isoToUnix(value.finishedAt) < isoToUnix(value.startedAt))
            errors ~= FieldError("finishedAt", "validation.finishedBeforeStarted");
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

/// BW technical name: 2..30 characters A-Z, 0-9, '_' and '/' (namespaces such as /ABC/NAME); it starts with a
/// letter, a digit (business content such as 0MATERIAL) or '/'.
bool isBwTechnicalName(string s) pure nothrow {
    if (s.length < 2 || s.length > 30)
        return false;
    foreach (c; s)
        if (!(c.isUpper || c.isDigit || c == '_' || c == '/'))
            return false;
    return s[0] != '_';
}

/// hh:mm (24 hours).
bool isClockTime(string s) pure nothrow {
    if (s.length != 5 || s[2] != ':' || !s[0].isDigit || !s[1].isDigit || !s[3].isDigit || !s[4].isDigit)
        return false;
    return (s[0] - '0') * 10 + (s[1] - '0') < 24 && (s[3] - '0') * 10 + (s[4] - '0') < 60;
}

unittest {
    InfoObject io;
    auto errors = validateEntity(io);
    assert(errors.length == 2); // technicalName, name
    io.technicalName = "zcustomer";
    io.name = "Customer";
    errors = validateEntity(io);
    assert(errors.length == 1 && errors[0].messageKey == "validation.technicalName");
    io.technicalName = "ZCUSTOMER";
    assert(validateEntity(io).length == 0);

    // Key figures are numeric and amounts need a currency.
    io.infoObjectType = InfoObjectType.keyFigure;
    errors = validateEntity(io);
    assert(errors.length == 1 && errors[0].messageKey == "validation.keyFigureType");
    io.dataType = BwDataType.curr;
    io.decimals = 2;
    errors = validateEntity(io);
    assert(errors.length == 1 && errors[0].field == "unitInfoObjectId");
    io.unitInfoObjectId = "IO-CUR";
    io.hasMasterData = true;
    errors = validateEntity(io);
    assert(errors.length == 1 && errors[0].messageKey == "validation.characteristicOnly");

    AnalysisAuthorization auth;
    auth.technicalName = "ZAA_REGION";
    auth.name = "Region EMEA";
    auth.infoObjectId = "IO-1";
    auth.operator = AuthOperator.between;
    auth.lowValue = "M";
    auth.highValue = "A";
    auth.validFrom = "2026-12-31";
    auth.validTo = "2026-01-01";
    errors = validateEntity(auth);
    assert(errors.length == 2 && errors[0].field == "validTo" && errors[1].messageKey == "validation.highBelowLow");

    ProcessChain chain;
    chain.technicalName = "ZPC_SALES";
    chain.name = "Sales nightly";
    chain.schedule = ScheduleType.daily;
    chain.startTime = "25:00";
    chain.status = ObjectStatus.active;
    errors = validateEntity(chain);
    assert(errors.length == 2 && errors[0].field == "startTime" && errors[1].field == "steps");

    PlanningObject po;
    po.technicalName = "ZPF_COPY";
    po.name = "Copy actual to plan";
    po.planningType = PlanningType.planningFunction;
    errors = validateEntity(po);
    assert(errors.length == 2 && errors[0].field == "functionType" && errors[1].field == "parentId");

    ApiDefinition api;
    api.technicalName = "ZAPI_SALES";
    api.name = "Sales API";
    api.path = "sales";
    errors = validateEntity(api);
    assert(errors.length == 2 && errors[0].field == "path" && errors[1].field == "queryId");

    assert(isBwTechnicalName("0MATERIAL") && isBwTechnicalName("/ABC/SALES_01") && !isBwTechnicalName("_X1"));
    assert(!isBwTechnicalName("Z") && !isBwTechnicalName("ZSALES-01"));
    assert(isClockTime("02:30") && !isClockTime("2:30") && !isClockTime("24:00"));

    assert(isoToUnix("1970-01-01T00:00:00Z") == 0);
    assert(isoToUnix("1970-01-01T01:00") == 3600);
    assert(isoToUnix("2026-12-03T10:00:00.123+01:00") == isoToUnix("2026-12-03T09:00:00Z"));
    assert(isoToUnix("2000-03-01 00:00:00Z") == 951_868_800);
    assert(isoToUnix("2026-12-03T25:00") == long.min);
    assert(isoToUnix("2026-12-03") == long.min);
    assert(isIsoDate("2026-12-03") && !isIsoDate("2026-13-03"));
}
