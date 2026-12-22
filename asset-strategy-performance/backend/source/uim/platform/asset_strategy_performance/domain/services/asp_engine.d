/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.services.asp_engine;

import std.algorithm.comparison : max;
import std.algorithm.searching : canFind;
import std.ascii : isDigit, isUpper, isLower;
import std.conv : to;
import std.string : strip;
import uim.platform.asset_strategy_performance.domain.entities;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.services.validator : isoToUnix;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Asset strategy rules that need no repositories (pure functions): FMEA risk priority, the 5 × 5 risk matrix and
/// the ABC criticality, indicator thresholds, maintenance schedules, revisions.
struct AspEngine {
    // --- FMEA ---------------------------------------------------------------------------------------------------

    /// Risk priority number: severity × occurrence × detection (1..1000).
    static long riskPriorityNumber(long severity, long occurrence, long detection) pure nothrow {
        return clamp10(severity) * clamp10(occurrence) * clamp10(detection);
    }

    /// Risk level of a failure mode. Hazardous severities (9, 10) are critical whatever their probability.
    static RiskLevel failureRisk(long rpn, long severity) pure nothrow {
        if (rpn >= 300 || severity >= 9) return RiskLevel.critical;
        if (rpn >= 150 || severity >= 8) return RiskLevel.high;
        if (rpn >= 60) return RiskLevel.medium;
        return RiskLevel.low;
    }

    /// Open failure modes still need a decision (mitigation, acceptance or closure).
    static bool isOpen(FailureModeStatus s) pure nothrow {
        with (FailureModeStatus) return s == identified || s == analyzed || s == mitigationPlanned;
    }

    /// Mitigation due date passed and the failure mode is still open. A date is due at the end of the day (UTC).
    static bool isOverdue(const ref FailureMode item, long nowUnix) pure nothrow {
        return isOpen(item.status) && dayPassed(item.dueDate, nowUnix);
    }

    // --- Risk & criticality assessment --------------------------------------------------------------------------

    /// Consequence of an assessment: its worst impact (1..5).
    static long consequenceOf(const ref Assessment a) pure nothrow {
        return max(clamp5(a.safetyImpact), clamp5(a.environmentalImpact), clamp5(a.productionImpact), clamp5(a.costImpact));
    }

    /// Risk level of a cell of the 5 × 5 risk matrix (score = likelihood × consequence).
    static RiskLevel matrixRisk(long score) pure nothrow {
        if (score >= 15) return RiskLevel.critical;
        if (score >= 10) return RiskLevel.high;
        if (score >= 5) return RiskLevel.medium;
        return RiskLevel.low;
    }

    /// ABC criticality: A (high) from score 12 or a catastrophic safety / environmental impact, B (medium) from score 6.
    static Criticality criticalityOf(long score, long safetyImpact, long environmentalImpact) pure nothrow {
        if (score >= 12 || safetyImpact >= 5 || environmentalImpact >= 5) return Criticality.high;
        if (score >= 6) return Criticality.medium;
        return Criticality.low;
    }

    /// Approved assessments whose review date passed.
    static bool isReviewOverdue(const ref Assessment a, long nowUnix) pure nothrow {
        return a.status == AssessmentStatus.approved && dayPassed(a.nextReviewDate, nowUnix);
    }

    // --- Condition monitoring -----------------------------------------------------------------------------------

    /// Thresholds are configured unless both are zero.
    static bool hasThresholds(const ref Indicator i) pure nothrow {
        return i.thresholdWarning != 0 || i.thresholdCritical != 0;
    }

    /// Status of an indicator from its last reading. Without a reading it is unknown, without thresholds normal.
    static IndicatorStatus indicatorStatus(const ref Indicator i) pure nothrow {
        if (!i.measuredAt.length) return IndicatorStatus.unknown;
        if (!hasThresholds(i)) return IndicatorStatus.normal;
        immutable v = i.currentValue;
        if (i.direction == ThresholdDirection.above) {
            if (v >= i.thresholdCritical) return IndicatorStatus.critical;
            if (v >= i.thresholdWarning) return IndicatorStatus.warning;
        } else {
            if (v <= i.thresholdCritical) return IndicatorStatus.critical;
            if (v <= i.thresholdWarning) return IndicatorStatus.warning;
        }
        return IndicatorStatus.normal;
    }

    /// Thresholds in the right order: warning before critical in the direction of deterioration.
    static bool thresholdsOrdered(const ref Indicator i) pure nothrow {
        if (!hasThresholds(i)) return true;
        return i.direction == ThresholdDirection.above ? i.thresholdWarning <= i.thresholdCritical
            : i.thresholdWarning >= i.thresholdCritical;
    }

    /// Worst condition of a set of indicators; unknown only if none has a reading.
    static IndicatorStatus worst(const IndicatorStatus[] states) pure nothrow {
        auto result = IndicatorStatus.unknown;
        foreach (s; states) result = max(result, s);
        return result;
    }

    // --- Maintenance --------------------------------------------------------------------------------------------

    /// Next maintenance date: last maintenance + interval (yyyy-mm-dd), or "" if either is missing.
    static string nextMaintenance(string lastDate, long intervalDays) pure nothrow {
        immutable last = isoToUnix(lastDate);
        if (last == long.min || intervalDays <= 0) return "";
        return isoDate(last + intervalDays * 86_400);
    }

    /// Equipment in operation whose next maintenance date passed (run-to-failure equipment is never overdue).
    static bool isMaintenanceOverdue(const ref Equipment e, long nowUnix) pure nothrow {
        if (e.maintenanceStrategy == MaintenanceStrategy.runToFailure) return false;
        if (e.status == EquipmentStatus.planned || e.status == EquipmentStatus.decommissioned) return false;
        return dayPassed(e.nextMaintenanceDate, nowUnix);
    }

    /// Equipment that still exists in the plant.
    static bool inService(EquipmentStatus s) pure nothrow {
        return s != EquipmentStatus.decommissioned;
    }

    // --- Documents ----------------------------------------------------------------------------------------------

    /// Steps of an instruction: one per line or separated by ';' (empty entries dropped, order kept).
    static string[] steps(string text) pure {
        string[] result;
        string current;
        void add() {
            auto s = current.strip;
            if (s.length) result ~= s;
            current = null;
        }
        foreach (char c; text) {
            if (c == '\n' || c == ';') add();
            else current ~= c;
        }
        add();
        return result;
    }

    /// Next revision: "A" → "B", "Z" → "AA", "01" → "02", "1.9" → "1.10", "" → "A".
    static string nextRevision(string revision) pure {
        auto r = revision.strip;
        if (!r.length) return "A";
        size_t i = r.length;
        if (r[$ - 1].isDigit) {
            while (i > 0 && r[i - 1].isDigit) i--;
            auto digits = r[i .. $];
            auto next = (digits.to!ulong + 1).to!string;
            while (next.length < digits.length) next = "0" ~ next;
            return r[0 .. i] ~ next;
        }
        if (r[$ - 1].isUpper || r[$ - 1].isLower) {
            immutable upper = r[$ - 1].isUpper;
            immutable first = upper ? 'A' : 'a', last = upper ? 'Z' : 'z';
            char[] s = r.dup;
            long k = cast(long) s.length - 1;
            while (k >= 0 && s[k] == last) s[k--] = first;
            if (k >= 0 && ((upper && s[k].isUpper) || (!upper && s[k].isLower)))
                s[k]++;
            else
                s = s[0 .. k + 1] ~ first ~ s[k + 1 .. $];
            return s.idup;
        }
        return r ~ ".1";
    }

    /// Days between two ISO timestamps (fractional), or NaN.
    static double daysBetween(string from, string to) pure nothrow {
        immutable a = isoToUnix(from), b = isoToUnix(to);
        return a == long.min || b == long.min ? double.nan : (b - a) / 86_400.0;
    }

    private static long clamp10(long v) pure nothrow {
        return v < 1 ? 1 : (v > 10 ? 10 : v);
    }

    private static long clamp5(long v) pure nothrow {
        return v < 1 ? 1 : (v > 5 ? 5 : v);
    }

    /// The day of an ISO date has passed (a date is due at the end of the day, UTC).
    private static bool dayPassed(string date, long nowUnix) pure nothrow {
        immutable due = isoToUnix(date);
        return due != long.min && due + 86_399 < nowUnix;
    }
}

/// yyyy-mm-dd of unix seconds (UTC).
string isoDate(long unix) pure nothrow {
    // civil from days (Howard Hinnant)
    long z = (unix >= 0 ? unix : unix - 86_399) / 86_400 + 719_468;
    immutable era = (z >= 0 ? z : z - 146_096) / 146_097;
    immutable doe = z - era * 146_097;
    immutable yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    immutable doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    immutable mp = (5 * doy + 2) / 153;
    immutable d = doy - (153 * mp + 2) / 5 + 1;
    immutable m = mp < 10 ? mp + 3 : mp - 9;
    immutable y = yoe + era * 400 + (m <= 2);
    char[10] s;
    s[0] = cast(char) ('0' + y / 1000 % 10);
    s[1] = cast(char) ('0' + y / 100 % 10);
    s[2] = cast(char) ('0' + y / 10 % 10);
    s[3] = cast(char) ('0' + y % 10);
    s[4] = '-';
    s[5] = cast(char) ('0' + m / 10);
    s[6] = cast(char) ('0' + m % 10);
    s[7] = '-';
    s[8] = cast(char) ('0' + d / 10);
    s[9] = cast(char) ('0' + d % 10);
    return s.idup;
}

/// Entries of a list field: separated by ',', ';' or a line break; a JSON array of strings is accepted as well.
string[] splitList(string text) pure {
    string[] result;
    string current;
    void add() {
        auto s = current.strip;
        if (s.length && !result.canFind(s)) result ~= s;
        current = null;
    }
    foreach (char c; text) {
        if (c == ',' || c == ';' || c == '\n') add();
        else if (c != '[' && c != ']' && c != '"') current ~= c;
    }
    add();
    return result;
}

string joinList(const string[] items) pure {
    import std.array : join;
    return items.join(",");
}

unittest {
    assert(splitList(" a, b;c\nb") == ["a", "b", "c"]);
    assert(splitList(`["S-1","S-2"]`) == ["S-1", "S-2"]);
    assert(splitList("").length == 0);

    // FMEA
    assert(AspEngine.riskPriorityNumber(8, 5, 6) == 240);
    assert(AspEngine.riskPriorityNumber(0, 12, 3) == 30);                // ratings are clamped to 1..10
    assert(AspEngine.failureRisk(240, 8) == RiskLevel.high);
    assert(AspEngine.failureRisk(40, 9) == RiskLevel.critical);          // hazardous severity
    assert(AspEngine.failureRisk(80, 4) == RiskLevel.medium && AspEngine.failureRisk(20, 2) == RiskLevel.low);
    FailureMode fm;
    fm.dueDate = "2026-12-05";
    assert(!AspEngine.isOverdue(fm, isoToUnix("2026-12-05T20:00:00Z")));
    assert(AspEngine.isOverdue(fm, isoToUnix("2026-12-06T00:00:00Z")));
    fm.status = FailureModeStatus.mitigated;
    assert(!AspEngine.isOverdue(fm, isoToUnix("2026-12-06T00:00:00Z")));

    // Risk matrix and criticality
    Assessment a;
    a.safetyImpact = 2;
    a.productionImpact = 4;
    assert(AspEngine.consequenceOf(a) == 4);
    assert(AspEngine.matrixRisk(16) == RiskLevel.critical && AspEngine.matrixRisk(12) == RiskLevel.high);
    assert(AspEngine.matrixRisk(6) == RiskLevel.medium && AspEngine.matrixRisk(4) == RiskLevel.low);
    assert(AspEngine.criticalityOf(12, 1, 1) == Criticality.high && AspEngine.criticalityOf(4, 5, 1) == Criticality.high);
    assert(AspEngine.criticalityOf(8, 2, 2) == Criticality.medium && AspEngine.criticalityOf(3, 1, 1) == Criticality.low);

    // Indicators
    Indicator t;
    assert(AspEngine.indicatorStatus(t) == IndicatorStatus.unknown);
    t.measuredAt = "2026-12-20T08:00:00Z";
    assert(AspEngine.indicatorStatus(t) == IndicatorStatus.normal);      // no thresholds
    t.thresholdWarning = 70;
    t.thresholdCritical = 85;
    t.currentValue = 72;
    assert(AspEngine.indicatorStatus(t) == IndicatorStatus.warning);
    t.currentValue = 90;
    assert(AspEngine.indicatorStatus(t) == IndicatorStatus.critical && AspEngine.thresholdsOrdered(t));
    t.direction = ThresholdDirection.below;                              // e.g. oil pressure
    assert(!AspEngine.thresholdsOrdered(t));
    t.thresholdWarning = 2.5;
    t.thresholdCritical = 1.5;
    t.currentValue = 2.0;
    assert(AspEngine.indicatorStatus(t) == IndicatorStatus.warning && AspEngine.thresholdsOrdered(t));
    assert(AspEngine.worst([IndicatorStatus.normal, IndicatorStatus.warning, IndicatorStatus.unknown]) == IndicatorStatus.warning);
    assert(AspEngine.worst([]) == IndicatorStatus.unknown);

    // Maintenance
    assert(AspEngine.nextMaintenance("2026-11-15", 30) == "2026-12-15");
    assert(AspEngine.nextMaintenance("2024-02-20", 10) == "2024-03-01");  // leap year
    assert(AspEngine.nextMaintenance("", 30) == "" && AspEngine.nextMaintenance("2026-11-15", 0) == "");
    Equipment e;
    e.status = EquipmentStatus.active;
    e.nextMaintenanceDate = "2026-12-01";
    assert(AspEngine.isMaintenanceOverdue(e, isoToUnix("2026-12-03T00:00:00Z")));
    e.maintenanceStrategy = MaintenanceStrategy.runToFailure;
    assert(!AspEngine.isMaintenanceOverdue(e, isoToUnix("2026-12-03T00:00:00Z")));
    assert(isoDate(0) == "1970-01-01" && isoDate(isoToUnix("2026-12-22T23:59:59Z")) == "2026-12-22");

    // Instructions
    assert(AspEngine.steps("Lock out\n\nDrain oil; Replace filter\n") == ["Lock out", "Drain oil", "Replace filter"]);
    assert(AspEngine.nextRevision("A") == "B" && AspEngine.nextRevision("Z") == "AA");
    assert(AspEngine.nextRevision("AZ") == "BA" && AspEngine.nextRevision("01") == "02");
    assert(AspEngine.nextRevision("1.9") == "1.10" && AspEngine.nextRevision("") == "A");
    assert(AspEngine.daysBetween("2026-12-01T00:00:00Z", "2026-12-03T12:00:00Z") == 2.5);
}
