/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.domain_test;

import uim.software.asset_performance;
import tests.support;

@safe unittest { // FMEA: RPN and risk class
    FailureMode fm;
    fm.severity = FailureSeverity.major; // 8
    fm.occurrenceProbability = 4;
    fm.detectability = 7;
    RiskCalculator.apply(fm);
    assert(fm.riskPriorityNumber == 224);
    assert(fm.riskClass == RiskClass.high);

    fm.severity = FailureSeverity.critical; fm.occurrenceProbability = 1; fm.detectability = 1;
    RiskCalculator.apply(fm);
    assert(fm.riskPriorityNumber == 10 && fm.riskClass == RiskClass.medium, "critical severity is at least medium");

    assert(RiskCalculator.rpn(FailureSeverity.minor, 0, 5) == 0);
}

@safe unittest { // indicator thresholds, normal and inverted scale
    assert(IndicatorEvaluator.evaluate("3.2", "4.5", "6.0") == IndicatorStatus.normal);
    assert(IndicatorEvaluator.evaluate("4.5", "4.5", "6.0") == IndicatorStatus.warning);
    assert(IndicatorEvaluator.evaluate("7", "4.5", "6.0") == IndicatorStatus.critical);
    assert(IndicatorEvaluator.evaluate("470", "480", "460") == IndicatorStatus.warning);
    assert(IndicatorEvaluator.evaluate("450", "480", "460") == IndicatorStatus.critical);
    assert(IndicatorEvaluator.evaluate("", "1", "2") == IndicatorStatus.unknown);
    assert(IndicatorEvaluator.evaluate("5", "", "") == IndicatorStatus.normal);
}

@safe unittest { // role hierarchy
    assert(AccessPolicy.allows(viewer, Permission.read));
    assert(!AccessPolicy.allows(viewer, Permission.write));
    assert(AccessPolicy.allows(editor, Permission.read) && AccessPolicy.allows(editor, Permission.write));
    assert(!AccessPolicy.allows(editor, Permission.administer));
    assert(AccessPolicy.allows(admin, Permission.administer));
    assert(!AccessPolicy.allows(Principal.init, Permission.read));
    assert(AccessPolicy.effectiveRoles(editor) == [cast(string) Role.display, Role.edit]);
}

@safe unittest { // validation
    import std.algorithm.searching : canFind;
    Equipment e;
    e.tenantId = "t";
    auto errs = EntityValidator.validate(e);
    assert(errs.canFind("name:required") && errs.canFind("serialNumber:required"));
    e.name = "P"; e.serialNumber = "S"; e.lastMaintenanceDate = "2026-05-01"; e.nextMaintenanceDate = "2026-04-01";
    assert(EntityValidator.validate(e) == ["nextMaintenanceDate:beforeStart"]);

    assert(EntityValidator.validatePassword("abc") == ["password:tooShort"]);
    assert(EntityValidator.validatePassword("abcdefgh") == ["password:weak"]);
    assert(EntityValidator.validatePassword("abcdefg1").length == 0);

    User u; u.tenantId = "t"; u.username = "bad name"; u.email = "nope"; u.roles = ["Root"];
    errs = EntityValidator.validate(u);
    assert(errs.canFind("username:invalid") && errs.canFind("email:invalid") && errs.canFind("roles:unknown"));
}
