/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.services.validator;

import std.algorithm.searching : all, canFind;
import std.ascii : isAlphaNum;
import std.regex : ctRegex, matchFirst;
import uim.software.asset_performance.domain.entities;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Pure business validation. Returns translatable field-level error keys ("field:reason").
struct EntityValidator {
    static string[] validate(in Equipment e) {
        string[] errs = common(e.name, e.tenantId);
        if (e.serialNumber.length == 0) errs ~= "serialNumber:required";
        errs ~= dateOrder(e.installationDate, e.commissioningDate, "commissioningDate");
        errs ~= dateOrder(e.lastMaintenanceDate, e.nextMaintenanceDate, "nextMaintenanceDate");
        return errs ~ dates(["installationDate": e.installationDate, "commissioningDate": e.commissioningDate,
            "warrantyEndDate": e.warrantyEndDate, "lastMaintenanceDate": e.lastMaintenanceDate,
            "nextMaintenanceDate": e.nextMaintenanceDate]);
    }

    static string[] validate(in Model m) {
        string[] errs = common(m.name, m.tenantId);
        if (m.manufacturer.length == 0) errs ~= "manufacturer:required";
        return errs;
    }

    static string[] validate(in Location l) {
        string[] errs = common(l.name, l.tenantId);
        if (l.parentLocationId.length && l.parentLocationId == l.id) errs ~= "parentLocationId:self";
        return errs;
    }

    static string[] validate(in FailureMode fm) {
        string[] errs = common(fm.name, fm.tenantId);
        if (fm.modelId.length == 0 && fm.equipmentId.length == 0) errs ~= "modelId:modelOrEquipment";
        if (fm.occurrenceProbability < 0 || fm.occurrenceProbability > 10) errs ~= "occurrenceProbability:range1to10";
        if (fm.detectability < 0 || fm.detectability > 10) errs ~= "detectability:range1to10";
        return errs;
    }

    static string[] validate(in Assessment a) {
        string[] errs = common(a.name, a.tenantId);
        if (a.score < 0 || a.score > 100) errs ~= "score:range0to100";
        if (a.status == AssessmentStatus.approved && a.approvedBy.length == 0) errs ~= "approvedBy:required";
        return errs ~ dates(["assessmentDate": a.assessmentDate, "nextReviewDate": a.nextReviewDate]);
    }

    static string[] validate(in Instruction i) {
        return common(i.name, i.tenantId) ~ dates(["effectiveDate": i.effectiveDate]);
    }

    static string[] validate(in Function f) {
        return common(f.name, f.tenantId);
    }

    static string[] validate(in Indicator ind) {
        string[] errs = common(ind.name, ind.tenantId);
        if (ind.equipmentId.length == 0) errs ~= "equipmentId:required";
        foreach (k, v; ["value": ind.value_, "thresholdWarning": ind.thresholdWarning, "thresholdCritical": ind.thresholdCritical])
            if (v.length && !isNumeric(v)) errs ~= k ~ ":number";
        return errs;
    }

    static string[] validate(in User u) {
        string[] errs;
        if (u.tenantId.length == 0) errs ~= "tenantId:required";
        if (u.username.length < 3 || u.username.length > 64
                || !u.username.all!(c => isAlphaNum(c) || c == '.' || c == '-' || c == '_' || c == '@'))
            errs ~= "username:invalid";
        if (u.email.length && !matchFirst(u.email, ctRegex!`^[^@\s]+@[^@\s]+\.[^@\s]+$`)) errs ~= "email:invalid";
        if (!["en", "de"].canFind(u.language)) errs ~= "language:unsupported";
        foreach (r; u.roles)
            if (![cast(string) Role.display, Role.edit, Role.admin].canFind(r)) errs ~= "roles:unknown";
        return errs;
    }

    /// Password policy for local users: min. 8 chars, letters and digits.
    static string[] validatePassword(string password) {
        import std.ascii : isAlpha, isDigit;
        import std.algorithm.searching : any;
        string[] errs;
        if (password.length < 8) errs ~= "password:tooShort";
        else if (!password.any!(c => isAlpha(c)) || !password.any!(c => isDigit(c))) errs ~= "password:weak";
        return errs;
    }

    static bool isIsoDate(string s) {
        return !!matchFirst(s, ctRegex!`^\d{4}-\d{2}-\d{2}`);
    }

    static bool isNumeric(string s) {
        import std.conv : to, ConvException;
        try { cast(void) s.to!double; return true; } catch (ConvException) { return false; }
    }

private:
    static string[] common(string name, string tenantId) {
        string[] errs;
        if (name.length == 0) errs ~= "name:required";
        if (name.length > 255) errs ~= "name:tooLong";
        if (tenantId.length == 0) errs ~= "tenantId:required";
        return errs;
    }

    static string[] dates(string[string] values) {
        string[] errs;
        foreach (k, v; values)
            if (v.length && !isIsoDate(v)) errs ~= k ~ ":date";
        return errs;
    }

    static string[] dateOrder(string first, string second, string field) {
        if (first.length >= 10 && second.length >= 10 && isIsoDate(first) && isIsoDate(second) && second[0 .. 10] < first[0 .. 10])
            return [field ~ ":beforeStart"];
        return null;
    }
}
