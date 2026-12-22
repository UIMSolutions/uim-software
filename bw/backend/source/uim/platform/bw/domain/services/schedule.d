/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.services.schedule;

import uim.platform.bw.domain.enumerations;

@safe:

/// Scheduling of process chains (all times UTC):
///   hourly  - every hour at the minute of `startTime`
///   daily   - every day at `startTime`
///   weekly  - every Monday at `startTime`
///   monthly - the first day of every month at `startTime`
///   manual  - never (returns long.min)
/// Returns the first run time strictly after `nowUnix` (unix seconds).
long nextRunAfter(ScheduleType schedule, string startTime, long nowUnix) pure nothrow {
    if (schedule == ScheduleType.manual || startTime.length != 5)
        return long.min;
    immutable hour = (startTime[0] - '0') * 10 + (startTime[1] - '0');
    immutable minute = (startTime[3] - '0') * 10 + (startTime[4] - '0');
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59)
        return long.min;

    immutable day = floorDiv(nowUnix, 86_400);
    final switch (schedule) {
    case ScheduleType.manual:
        return long.min;
    case ScheduleType.hourly: {
        long t = floorDiv(nowUnix, 3600) * 3600 + minute * 60L;
        return t > nowUnix ? t : t + 3600;
    }
    case ScheduleType.daily: {
        long t = day * 86_400 + hour * 3600L + minute * 60L;
        return t > nowUnix ? t : t + 86_400;
    }
    case ScheduleType.weekly: {
        // 1970-01-01 was a Thursday: (day + 3) % 7 == 0 on Mondays.
        immutable sinceMonday = (day + 3) % 7;
        long t = (day - sinceMonday) * 86_400 + hour * 3600L + minute * 60L;
        return t > nowUnix ? t : t + 7 * 86_400;
    }
    case ScheduleType.monthly: {
        int y, m, d;
        civilFromDays(day, y, m, d);
        long t = daysFromCivil(y, m, 1) * 86_400 + hour * 3600L + minute * 60L;
        if (t > nowUnix) return t;
        if (++m > 12) { m = 1; y++; }
        return daysFromCivil(y, m, 1) * 86_400 + hour * 3600L + minute * 60L;
    }
    }
}

private long floorDiv(long a, long b) pure nothrow {
    return a >= 0 ? a / b : -((-a + b - 1) / b);
}

/// Days since 1970-01-01 of a civil date (Howard Hinnant).
private long daysFromCivil(long y, int m, int d) pure nothrow {
    y -= m <= 2;
    immutable era = (y >= 0 ? y : y - 399) / 400;
    immutable yoe = y - era * 400;
    immutable doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
    immutable doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146_097 + doe - 719_468;
}

private void civilFromDays(long z, out int y, out int m, out int d) pure nothrow {
    z += 719_468;
    immutable era = (z >= 0 ? z : z - 146_096) / 146_097;
    immutable doe = z - era * 146_097;
    immutable yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    immutable doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    immutable mp = (5 * doy + 2) / 153;
    d = cast(int) (doy - (153 * mp + 2) / 5 + 1);
    m = cast(int) (mp < 10 ? mp + 3 : mp - 9);
    y = cast(int) (yoe + era * 400 + (m <= 2));
}

unittest {
    // 2026-12-09 is a Wednesday; 10:30:00 UTC.
    enum now = 1_796_812_200;
    enum midnight = now - (10 * 3600 + 30 * 60);
    assert(nextRunAfter(ScheduleType.manual, "02:00", now) == long.min);
    assert(nextRunAfter(ScheduleType.daily, "bogus", now) == long.min);
    assert(nextRunAfter(ScheduleType.hourly, "02:15", now) == midnight + 11 * 3600 + 15 * 60);
    assert(nextRunAfter(ScheduleType.hourly, "02:45", now) == midnight + 10 * 3600 + 45 * 60);
    assert(nextRunAfter(ScheduleType.daily, "02:00", now) == midnight + 86_400 + 2 * 3600);
    assert(nextRunAfter(ScheduleType.daily, "23:00", now) == midnight + 23 * 3600);
    // next Monday: 2026-12-14
    assert(nextRunAfter(ScheduleType.weekly, "02:00", now) == midnight + 5 * 86_400 + 2 * 3600);
    // 2027-01-01
    assert(nextRunAfter(ScheduleType.monthly, "02:00", now) == midnight + 23 * 86_400 + 2 * 3600);
    // exactly at the start time: the next period
    assert(nextRunAfter(ScheduleType.daily, "10:30", now) == now + 86_400);
}
