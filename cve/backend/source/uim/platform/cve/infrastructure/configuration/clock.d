module uim.platform.cve.infrastructure.configuration.clock;

import core.time : days, Duration;
import std.datetime.systime : Clock, SysTime;
import std.datetime.timezone : UTC;
import std.datetime.date : Date;
import uim.platform.cve.ports.services : IClock;

@safe:

class SystemClock : IClock {
    long now() { return Clock.currTime(UTC()).toUnixTime; }

    string iso() {
        auto t = Clock.currTime(UTC());
        t.fracSecs = Duration.zero;
        return t.toISOExtString;
    }

    string date(int plusDays = 0) {
        return (cast(Date) (Clock.currTime(UTC()) + plusDays.days)).toISOExtString;
    }
}
