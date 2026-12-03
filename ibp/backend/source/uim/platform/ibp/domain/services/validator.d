/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.ibp.domain.entities;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.exceptions;
import uim.platform.ibp.domain.types;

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
    }}

    // Periods and horizons
    static if (__traits(hasMember, T, "periodStart") && __traits(hasMember, T, "periodEnd")) {
        if (value.periodStart.length && value.periodEnd.length && value.periodEnd < value.periodStart)
            errors ~= FieldError("periodEnd", "validation.endBeforeStart");
    }
    static if (is(T == PlanningArea)) {
        if (value.horizonStart.length && value.horizonEnd.length && value.horizonEnd < value.horizonStart)
            errors ~= FieldError("horizonEnd", "validation.endBeforeStart");
    }
    static if (is(T == SopCycle)) {
        if (value.cyclePeriod.length && !isPeriod(value.cyclePeriod))
            errors ~= FieldError("cyclePeriod", "validation.period");
    }
    // A plan can only be signed off with a consensus quantity.
    static if (is(T == DemandPlan)) {
        if ((value.status == PlanStatus.approved || value.status == PlanStatus.released) && value.consensusQuantity <= 0)
            errors ~= FieldError("consensusQuantity", "validation.consensusRequired");
    }
    static if (is(T == InventoryPlan)) {
        if (value.targetStock > 0 && value.safetyStock > value.targetStock)
            errors ~= FieldError("safetyStock", "validation.safetyAboveTarget");
    }
    // Order confirmation must match the status: full, partial or none.
    static if (is(T == ResponsePlan)) {
        if (value.confirmedQuantity > value.requestedQuantity)
            errors ~= FieldError("confirmedQuantity", "validation.overConfirmation");
        else if (value.status == ResponseStatus.confirmed
                && (value.requestedQuantity <= 0 || value.confirmedQuantity != value.requestedQuantity))
            errors ~= FieldError("confirmedQuantity", "validation.fullConfirmation");
        else if (value.status == ResponseStatus.partiallyConfirmed
                && (value.confirmedQuantity <= 0 || value.confirmedQuantity >= value.requestedQuantity))
            errors ~= FieldError("confirmedQuantity", "validation.partialConfirmation");
    }
    static if (is(T == Workspace)) {
        if ((value.status == WorkspaceStatus.agreed || value.status == WorkspaceStatus.closed)
                && value.decision.strip.length == 0)
            errors ~= FieldError("decision", "validation.decisionRequired");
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

/// yyyy-mm planning period.
bool isPeriod(string s) pure nothrow {
    if (s.length != 7 || s[4] != '-')
        return false;
    foreach (i, c; s)
        if (i != 4 && !c.isDigit)
            return false;
    immutable month = (s[5] - '0') * 10 + (s[6] - '0');
    return month >= 1 && month <= 12;
}

unittest {
    DemandPlan plan;
    auto errors = validateEntity(plan);
    assert(errors.length == 3); // name, planningAreaId, productId
    plan.name = "Coffee EU";
    plan.planningAreaId = "PA-1";
    plan.productId = "FG-100";
    plan.periodStart = "2027-02-01";
    plan.periodEnd = "2027-01-31";
    plan.status = PlanStatus.approved;
    errors = validateEntity(plan);
    assert(errors.length == 2 && errors[0].field == "periodEnd" && errors[1].field == "consensusQuantity");

    ResponsePlan order;
    order.orderNumber = "SO-1";
    order.planningAreaId = "PA-1";
    order.productId = "FG-100";
    order.requestedQuantity = 100;
    order.confirmedQuantity = 60;
    order.status = ResponseStatus.confirmed;
    errors = validateEntity(order);
    assert(errors.length == 1 && errors[0].messageKey == "validation.fullConfirmation");
    order.status = ResponseStatus.partiallyConfirmed;
    assert(validateEntity(order).length == 0);
    order.confirmedQuantity = 120;
    assert(validateEntity(order)[0].messageKey == "validation.overConfirmation");

    SopCycle cycle;
    cycle.name = "December";
    cycle.planningAreaId = "PA-1";
    cycle.cyclePeriod = "2026-13";
    assert(validateEntity(cycle)[0].messageKey == "validation.period");

    Workspace w;
    w.title = "Supplier allocation";
    w.planningAreaId = "PA-1";
    w.status = WorkspaceStatus.agreed;
    assert(validateEntity(w)[0].field == "decision");

    PlanningArea area;
    area.code = "EU";
    area.name = "Europe";
    area.currency = "eur";
    assert(validateEntity(area).length == 1);

    assert(isIsoDate("2026-12-03"));
    assert(!isIsoDate("2026-13-03"));
    assert(isPeriod("2026-12") && !isPeriod("2026-1"));
}
