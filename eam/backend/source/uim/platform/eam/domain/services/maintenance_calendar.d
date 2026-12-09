/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.services.maintenance_calendar;

import std.datetime.date : AllowDayOverflow, Date, DateTimeException;
import uim.platform.eam.domain.entities;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.services.validator : isIsoDate, isoToUnix;

@safe:

/// Date arithmetic of maintenance (pure business rules, no I/O): cycles of preventive maintenance plans,
/// required dates from the priority of a notification and reliability figures (time to repair).
struct MaintenanceCalendar {
    /// True for cycle units that are scheduled by the calendar (counter-based cycles are not).
    static bool isCalendarUnit(CycleUnit unit) pure nothrow {
        return unit == CycleUnit.days || unit == CycleUnit.weeks || unit == CycleUnit.months || unit == CycleUnit.years;
    }

    /// The date `cycles` cycles after `isoDate` (yyyy-mm-dd). Month ends are clamped (31 Jan + 1 month = 28/29 Feb).
    /// Empty for counter-based units or invalid dates.
    static string addCycle(string isoDate, long length, CycleUnit unit, long cycles = 1) {
        if (!isIsoDate(isoDate) || !isCalendarUnit(unit) || length <= 0) return "";
        try {
            auto d = Date.fromISOExtString(isoDate);
            immutable n = length * cycles;
            final switch (unit) {
            case CycleUnit.days: d = d + days(n); break;
            case CycleUnit.weeks: d = d + days(7 * n); break;
            case CycleUnit.months: d.add!"months"(n, AllowDayOverflow.no); break;
            case CycleUnit.years: d.add!"years"(n, AllowDayOverflow.no); break;
            case CycleUnit.operatingHours, CycleUnit.kilometers: return "";
            }
            return d.toISOExtString();
        } catch (DateTimeException) {
            return "";
        }
    }

    /// `isoDate` plus a number of days (may be negative).
    static string addDays(string isoDate, long n) {
        if (!isIsoDate(isoDate)) return "";
        try {
            return (Date.fromISOExtString(isoDate) + days(n)).toISOExtString();
        } catch (DateTimeException) {
            return "";
        }
    }

    /// Days the work on a notification may start / must end after it is reported (SAP PM priority types).
    static long[2] requiredWindowDays(Priority p) pure nothrow {
        final switch (p) {
        case Priority.veryHigh: return [0, 1];
        case Priority.high: return [0, 3];
        case Priority.medium: return [0, 14];
        case Priority.low: return [0, 30];
        }
    }

    /// A plan is due when it is active, scheduled by the calendar and its next due date lies within the call horizon.
    static bool isDue(const ref MaintenancePlan plan, string today) {
        if (plan.status != PlanStatus.active || !isCalendarUnit(plan.cycleUnit) || !plan.nextDueDate.length)
            return false;
        auto horizon = addDays(today, plan.leadTimeDays);
        return horizon.length && plan.nextDueDate <= horizon;
    }

    /// Hours between two ISO date-times; NaN when one of them is missing or invalid.
    static double hoursBetween(string fromIso, string toIso) pure nothrow {
        immutable a = isoToUnix(fromIso), b = isoToUnix(toIso);
        if (a == long.min || b == long.min || b < a) return double.nan;
        return (b - a) / 3600.0;
    }

    private static auto days(long n) pure nothrow {
        import core.time : dur;
        return dur!"days"(n);
    }
}

unittest {
    with (MaintenanceCalendar) {
        assert(addCycle("2026-01-31", 1, CycleUnit.months) == "2026-02-28");
        assert(addCycle("2026-12-03", 2, CycleUnit.weeks) == "2026-12-17");
        assert(addCycle("2024-02-29", 1, CycleUnit.years) == "2025-02-28");
        assert(addCycle("2026-12-03", 3, CycleUnit.months, 2) == "2027-06-03");
        assert(addCycle("2026-12-03", 500, CycleUnit.operatingHours) == "");
        assert(addDays("2026-12-30", 5) == "2027-01-04" && addDays("bogus", 1) == "");
        assert(requiredWindowDays(Priority.veryHigh)[1] == 1);
        assert(hoursBetween("2026-12-03T08:00:00Z", "2026-12-03T11:30:00Z") == 3.5);

        MaintenancePlan p;
        p.cycleUnit = CycleUnit.months;
        p.leadTimeDays = 14;
        p.nextDueDate = "2026-12-20";
        assert(isDue(p, "2026-12-06") && !isDue(p, "2026-12-05"));
        p.status = PlanStatus.suspended;
        assert(!isDue(p, "2026-12-06"));
    }
}
