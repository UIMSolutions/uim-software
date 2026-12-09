/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.services.validator;

import std.algorithm.searching : all, canFind;
import std.ascii : isDigit, isUpper;
import std.conv : to;
import std.string : representation, strip;
import std.traits : FieldNameTuple, hasUDA, getUDAs, isNumeric, isSomeString;
import uim.platform.siem.domain.entities;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.exceptions;
import uim.platform.siem.domain.services.detection_engine : DetectionEngine;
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

    static if (is(T == Asset)) {
        if (value.ipAddress.length && !isPlausibleIp(value.ipAddress))
            errors ~= FieldError("ipAddress", "validation.ipAddress");
    }
    static if (is(T == ThreatIndicator)) {
        auto v = value.value.strip;
        final switch (value.indicatorType) {
        case IndicatorType.ip:
            if (v.length && !isPlausibleIp(v)) errors ~= FieldError("value", "validation.ipAddress");
            break;
        case IndicatorType.fileHash:
            if (v.length && !isHexHash(v)) errors ~= FieldError("value", "validation.fileHash");
            break;
        case IndicatorType.email:
            if (v.length && (!v.canFind('@') || v.canFind(' '))) errors ~= FieldError("value", "validation.email");
            break;
        case IndicatorType.domain, IndicatorType.url, IndicatorType.fileName, IndicatorType.userAgent:
            break;
        }
    }
    static if (is(T == CorrelationRule)) {
        if (value.ruleType == RuleType.threshold && value.threshold < 2)
            errors ~= FieldError("threshold", "validation.thresholdMin");
        if (value.ruleType == RuleType.threshold && value.windowSeconds <= 0)
            errors ~= FieldError("windowSeconds", "validation.positive");
        if (value.matchField.strip.length && !DetectionEngine.isEventField(value.matchField.strip))
            errors ~= FieldError("matchField", "validation.eventField", [value.matchField]);
        if (value.matchField.strip.length && !value.matchValue.strip.length && value.matchOperator != MatchOperator.equals
                && value.matchOperator != MatchOperator.notEquals)
            errors ~= FieldError("matchValue", "validation.required");
    }
    static if (is(T == SecurityEvent)) {
        if (value.sourceIp.length && !isPlausibleIp(value.sourceIp))
            errors ~= FieldError("sourceIp", "validation.ipAddress");
        if (value.destinationIp.length && !isPlausibleIp(value.destinationIp))
            errors ~= FieldError("destinationIp", "validation.ipAddress");
        if (value.status == EventStatus.suppressed && !value.suppressionReason.strip.length)
            errors ~= FieldError("suppressionReason", "validation.suppressionReasonRequired");
    }
    static if (is(T == Alert)) {
        if ((value.status == AlertStatus.resolved || value.status == AlertStatus.falsePositive)
                && !value.resolution.strip.length)
            errors ~= FieldError("resolution", "validation.resolutionRequired");
        if (value.status == AlertStatus.escalated && !value.incidentId.length)
            errors ~= FieldError("incidentId", "validation.incidentRequired");
        if (value.firstSeenAt.length && value.lastSeenAt.length && isoToUnix(value.lastSeenAt) < isoToUnix(value.firstSeenAt))
            errors ~= FieldError("lastSeenAt", "validation.lastBeforeFirst");
    }
    static if (is(T == Incident)) {
        if (value.status == IncidentStatus.closed && !value.summary.strip.length)
            errors ~= FieldError("summary", "validation.summaryRequired");
        if (value.status == IncidentStatus.closed && value.severity >= Severity.high && !value.lessonsLearned.strip.length)
            errors ~= FieldError("lessonsLearned", "validation.lessonsLearnedRequired");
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

/// IPv4 dotted quad or an IPv6 address (hex groups with ':'); an optional /prefix is accepted (CIDR).
bool isPlausibleIp(string s) pure nothrow {
    import std.ascii : isHexDigit;
    import std.string : indexOf;

    auto slash = s.indexOf('/');
    if (slash >= 0) {
        auto prefix = s[slash + 1 .. $];
        if (!prefix.length || prefix.length > 3 || !prefix.representation.all!(c => isDigit(c)))
            return false;
        s = s[0 .. slash];
    }
    if (s.indexOf(':') >= 0) {
        if (s.length < 2 || s.length > 39) return false;
        foreach (c; s) if (!(c.isHexDigit || c == ':')) return false;
        return true;
    }
    int parts, digits, value;
    foreach (c; s) {
        if (c == '.') {
            if (digits == 0) return false;
            parts++;
            digits = value = 0;
        } else if (c.isDigit) {
            value = value * 10 + (c - '0');
            if (++digits > 3 || value > 255) return false;
        } else return false;
    }
    return parts == 3 && digits > 0;
}

/// MD5, SHA-1 or SHA-256 in hex.
bool isHexHash(string s) pure nothrow {
    import std.ascii : isHexDigit;

    return (s.length == 32 || s.length == 40 || s.length == 64) && s.representation.all!(c => isHexDigit(c));
}

unittest {
    Asset a;
    auto errors = validateEntity(a);
    assert(errors.length == 2); // assetTag, name
    a.assetTag = "SRV-001";
    a.name = "Domain controller";
    a.ipAddress = "10.0.0.300";
    errors = validateEntity(a);
    assert(errors.length == 1 && errors[0].messageKey == "validation.ipAddress");
    a.ipAddress = "10.0.0.0/24";
    assert(validateEntity(a).length == 0);

    ThreatIndicator i;
    i.value = "abc";
    i.indicatorType = IndicatorType.fileHash;
    assert(validateEntity(i)[0].messageKey == "validation.fileHash");
    i.value = "44d88612fea8a8f36de82e1278abb02f";
    assert(validateEntity(i).length == 0);

    CorrelationRule r;
    r.ruleCode = "DET-1";
    r.name = "Brute force";
    r.ruleType = RuleType.threshold;
    r.threshold = 1;
    r.matchField = "bogus";
    errors = validateEntity(r);
    assert(errors.length == 2 && errors[0].field == "threshold" && errors[1].messageKey == "validation.eventField");

    SecurityEvent e;
    e.timestamp = "2026-12-09T10:00:00Z";
    e.message = "x";
    e.sourceIp = "2001:db8::1";
    e.sourcePort = 70_000;
    e.status = EventStatus.suppressed;
    errors = validateEntity(e);
    assert(errors.length == 2 && errors[0].messageKey == "validation.range" && errors[1].field == "suppressionReason");

    Alert al;
    al.title = "x";
    al.status = AlertStatus.escalated;
    al.firstSeenAt = "2026-12-09T10:00:00Z";
    al.lastSeenAt = "2026-12-09T09:00:00Z";
    errors = validateEntity(al);
    assert(errors.length == 2 && errors[0].field == "incidentId" && errors[1].field == "lastSeenAt");

    Incident inc;
    inc.title = "Ransomware";
    inc.severity = Severity.critical;
    inc.status = IncidentStatus.closed;
    errors = validateEntity(inc);
    assert(errors.length == 2 && errors[0].field == "summary" && errors[1].field == "lessonsLearned");

    assert(isoToUnix("1970-01-01T00:00:00Z") == 0);
    assert(isoToUnix("1970-01-01T01:00") == 3600);
    assert(isoToUnix("2026-12-03T10:00:00.123+01:00") == isoToUnix("2026-12-03T09:00:00Z"));
    assert(isoToUnix("2000-03-01 00:00:00Z") == 951_868_800);
    assert(isoToUnix("2026-12-03T25:00") == long.min);
    assert(isoToUnix("2026-12-03") == long.min);
    assert(isIsoDate("2026-12-03") && !isIsoDate("2026-13-03"));
    assert(isPlausibleIp("192.168.1.1") && !isPlausibleIp("192.168.1") && !isPlausibleIp("a.b.c.d"));
}
