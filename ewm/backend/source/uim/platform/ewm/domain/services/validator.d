/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.services.validator;

import std.algorithm.searching : all;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.ewm.domain.entities;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.exceptions;
import uim.platform.ewm.domain.types;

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

    static if (is(T == Warehouse)) {
        if (value.warehouseNumber.length && !isWarehouseNumber(value.warehouseNumber))
            errors ~= FieldError("warehouseNumber", "validation.warehouseNumber");
    }
    static if (is(T == StockItem)) {
        if (value.goodsReceiptDate.length && value.bestBeforeDate.length && value.bestBeforeDate < value.goodsReceiptDate)
            errors ~= FieldError("bestBeforeDate", "validation.endBeforeStart");
    }
    static if (is(T == HandlingUnit)) {
        if (value.maxWeightKg > 0 && value.grossWeightKg > value.maxWeightKg)
            errors ~= FieldError("grossWeightKg", "validation.overweight", [value.maxWeightKg.to!string]);
    }
    // A goods receipt needs a received quantity.
    static if (is(T == InboundDelivery)) {
        if ((value.status == InboundStatus.received || value.status == InboundStatus.putawayCompleted)
                && value.receivedQuantity <= 0)
            errors ~= FieldError("receivedQuantity", "validation.receivedQuantityRequired");
    }
    static if (is(T == OutboundDelivery)) {
        if (value.requestedQuantity > 0 && value.pickedQuantity > value.requestedQuantity)
            errors ~= FieldError("pickedQuantity", "validation.overpick");
    }
    // Source and destination bins follow from the process type.
    static if (is(T == WarehouseTask)) {
        if (value.quantity <= 0)
            errors ~= FieldError("quantity", "validation.positive");
        final switch (value.processType) {
        case ProcessType.putaway:
            if (!value.destinationBinId.length) errors ~= FieldError("destinationBinId", "validation.required");
            break;
        case ProcessType.picking:
            if (!value.sourceBinId.length) errors ~= FieldError("sourceBinId", "validation.required");
            break;
        case ProcessType.replenishment, ProcessType.internalMove:
            if (!value.sourceBinId.length) errors ~= FieldError("sourceBinId", "validation.required");
            if (!value.destinationBinId.length) errors ~= FieldError("destinationBinId", "validation.required");
            break;
        }
        if (value.sourceBinId.length && value.sourceBinId == value.destinationBinId)
            errors ~= FieldError("destinationBinId", "validation.sameBin");
        if (value.confirmedQuantity > value.quantity)
            errors ~= FieldError("confirmedQuantity", "validation.overConfirmation");
    }
    // Inventory differences must be explained before they are posted.
    static if (is(T == PhysicalInventory)) {
        if (value.status == CountStatus.posted && value.countedQuantity != value.bookQuantity
                && value.differenceReason.strip.length == 0)
            errors ~= FieldError("differenceReason", "validation.reasonRequired");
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

/// Warehouse number: four characters A-Z / 0-9.
bool isWarehouseNumber(string s) pure nothrow {
    if (s.length != 4)
        return false;
    foreach (c; s)
        if (!(c.isDigit || c.isUpper))
            return false;
    return true;
}

unittest {
    WarehouseTask task;
    auto errors = validateEntity(task);
    assert(errors.length == 4); // warehouseId, productId, quantity, destinationBinId (putaway)
    task.warehouseId = "WH-1";
    task.productId = "PRD-1";
    task.quantity = 10;
    task.processType = ProcessType.internalMove;
    task.sourceBinId = "BIN-1";
    task.destinationBinId = "BIN-1";
    task.confirmedQuantity = 12;
    errors = validateEntity(task);
    assert(errors.length == 2 && errors[0].messageKey == "validation.sameBin"
        && errors[1].messageKey == "validation.overConfirmation");
    task.destinationBinId = "BIN-2";
    task.confirmedQuantity = 10;
    assert(validateEntity(task).length == 0);

    Warehouse wh;
    wh.warehouseNumber = "17x0";
    wh.name = "Hamburg";
    wh.country = "de";
    errors = validateEntity(wh);
    assert(errors.length == 2 && errors[0].field == "country" && errors[1].field == "warehouseNumber");
    wh.warehouseNumber = "1710";
    wh.country = "DE";
    assert(validateEntity(wh).length == 0);

    InboundDelivery inbound;
    inbound.deliveryNumber = "ASN-1";
    inbound.warehouseId = "WH-1";
    inbound.status = InboundStatus.received;
    assert(validateEntity(inbound)[0].messageKey == "validation.receivedQuantityRequired");

    PhysicalInventory count;
    count.warehouseId = "WH-1";
    count.storageBinId = "BIN-1";
    count.productId = "PRD-1";
    count.bookQuantity = 10;
    count.countedQuantity = 8;
    count.status = CountStatus.posted;
    assert(validateEntity(count)[0].field == "differenceReason");
    count.differenceReason = "damaged";
    assert(validateEntity(count).length == 0);

    HandlingUnit hu;
    hu.huNumber = "340012345678901234";
    hu.warehouseId = "WH-1";
    hu.maxWeightKg = 1000;
    hu.grossWeightKg = 1200;
    assert(validateEntity(hu)[0].messageKey == "validation.overweight");

    StorageBin bin;
    bin.binCode = "0010-01";
    bin.warehouseId = "WH-1";
    bin.lastCountDate = "2026-02-30";   // plausible enough for the cheap check
    assert(validateEntity(bin).length == 0);
    bin.lastCountDate = "2026-13-01";
    assert(validateEntity(bin)[0].messageKey == "validation.date");

    assert(isIsoDate("2026-12-03"));
    assert(!isIsoDate("2026-13-03"));
    assert(isWarehouseNumber("1710") && isWarehouseNumber("EWM1") && !isWarehouseNumber("171"));
}
