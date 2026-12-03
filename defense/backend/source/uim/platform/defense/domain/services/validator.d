/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.defense.domain.entities;
import uim.platform.defense.domain.exceptions;
import uim.platform.defense.domain.types;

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
    static if (__traits(hasMember, T, "plannedStart") && __traits(hasMember, T, "plannedEnd")) {
        if (value.plannedStart.length && value.plannedEnd.length && value.plannedEnd < value.plannedStart)
            errors ~= FieldError("plannedEnd", "validation.endBeforeStart");
    }
    static if (is(T == ReadinessProfile)) {
        if (value.missionPlanId.length == 0 && value.contingentId.length == 0)
            errors ~= FieldError("contingentId", "validation.required");
    }
    static if (is(T == RedeploymentOrder)) {
        if (value.originLocationId.length && value.originLocationId == value.destinationLocationId)
            errors ~= FieldError("destinationLocationId", "validation.sameLocation");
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

unittest {
    MissionPlan plan;
    auto errors = validateEntity(plan);
    assert(errors.length == 2); // reference + name
    plan.reference = "OP-1";
    plan.name = "Op";
    plan.plannedStart = "2026-05-02";
    plan.plannedEnd = "2026-05-01";
    errors = validateEntity(plan);
    assert(errors.length == 1 && errors[0].field == "plannedEnd");

    BudgetTrigger trigger;
    trigger.missionPlanId = "MP-1";
    trigger.currency = "eur";
    trigger.amount = -1;
    errors = validateEntity(trigger);
    assert(errors.length == 2);

    assert(isIsoDate("2026-12-03"));
    assert(!isIsoDate("2026-13-03"));
    assert(!isIsoDate("03.12.2026"));
}
