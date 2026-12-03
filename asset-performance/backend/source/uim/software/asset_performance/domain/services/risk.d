/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.services.risk;

import std.conv : to, ConvException;
import uim.software.asset_performance.domain.entities;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// FMEA risk logic: RPN = Severity x Occurrence x Detection, each on a 1..10 scale.
struct RiskCalculator {
    static int severityScore(FailureSeverity s) pure nothrow @nogc {
        final switch (s) {
            case FailureSeverity.critical: return 10;
            case FailureSeverity.major: return 8;
            case FailureSeverity.moderate: return 5;
            case FailureSeverity.minor: return 3;
            case FailureSeverity.negligible: return 1;
        }
    }

    static int rpn(FailureSeverity s, int occurrence, int detectability) pure nothrow @nogc {
        if (occurrence <= 0 || detectability <= 0) return 0;
        return severityScore(s) * occurrence * detectability;
    }

    static RiskClass classify(int rpnValue, FailureSeverity s) pure nothrow @nogc {
        // A critical severity is always at least medium risk, regardless of RPN.
        if (rpnValue >= 200) return RiskClass.high;
        if (rpnValue >= 100 || s == FailureSeverity.critical) return RiskClass.medium;
        return RiskClass.low;
    }

    /// Derives RPN (when occurrence and detectability are given) and the risk class.
    static void apply(ref FailureMode fm) pure nothrow @nogc {
        auto computed = rpn(fm.severity, fm.occurrenceProbability, fm.detectability);
        if (computed > 0) fm.riskPriorityNumber = computed;
        fm.riskClass = classify(fm.riskPriorityNumber, fm.severity);
    }
}

/// Derives the condition status of an indicator from its value and thresholds.
/// If critical < warning the scale is inverted (lower values are worse, e.g. flow rate).
struct IndicatorEvaluator {
    static IndicatorStatus evaluate(string value, string warning, string critical) {
        double v, w, c;
        if (!parse(value, v)) return IndicatorStatus.unknown;
        immutable hasW = parse(warning, w), hasC = parse(critical, c);
        if (!hasW && !hasC) return IndicatorStatus.normal;
        immutable inverted = hasW && hasC && c < w;
        if (hasC && (inverted ? v <= c : v >= c)) return IndicatorStatus.critical;
        if (hasW && (inverted ? v <= w : v >= w)) return IndicatorStatus.warning;
        return IndicatorStatus.normal;
    }

    static void apply(ref Indicator ind) {
        ind.status = evaluate(ind.value_, ind.thresholdWarning, ind.thresholdCritical);
    }

    private static bool parse(string s, out double result) {
        if (s.length == 0) return false;
        try { result = s.to!double; return true; } catch (ConvException) { return false; }
    }
}
