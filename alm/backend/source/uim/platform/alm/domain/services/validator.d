/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.services.validator;

import std.algorithm.searching : all, startsWith;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.alm.domain.entities;
import uim.platform.alm.domain.exceptions;
import uim.platform.alm.domain.types;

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
    static if (is(T == Deployment)) {
        if (value.startedAt.length && value.finishedAt.length && value.finishedAt < value.startedAt)
            errors ~= FieldError("finishedAt", "validation.endBeforeStart");
    }
    static if (is(T == Task)) {
        if (value.dependencyTaskId.length && value.dependencyTaskId == value.id)
            errors ~= FieldError("dependencyTaskId", "validation.selfReference");
    }
    static if (__traits(hasMember, T, "url")) {
        if (value.url.length && !(value.url.startsWith("https://") || value.url.startsWith("http://")))
            errors ~= FieldError("url", "validation.url");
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
    Project project;
    auto errors = validateEntity(project);
    assert(errors.length == 2); // name + solutionId
    project.name = "S/4 rollout";
    project.solutionId = "SOL-1";
    project.plannedStart = "2027-05-02";
    project.plannedEnd = "2027-05-01";
    errors = validateEntity(project);
    assert(errors.length == 1 && errors[0].field == "plannedEnd");

    project.plannedEnd = "2027-06-01";
    project.currency = "eur";
    project.budget = -1;
    errors = validateEntity(project);
    assert(errors.length == 2);

    Task task;
    task.id = "TSK-1";
    task.title = "Configure";
    task.projectId = "PRJ-1";
    task.dependencyTaskId = "TSK-1";
    errors = validateEntity(task);
    assert(errors.length == 1 && errors[0].messageKey == "validation.selfReference");

    Environment env;
    env.name = "QA";
    env.url = "ftp://qa";
    assert(validateEntity(env).length == 1);

    assert(isIsoDate("2026-12-03"));
    assert(!isIsoDate("2026-13-03"));
    assert(!isIsoDate("03.12.2026"));
}
