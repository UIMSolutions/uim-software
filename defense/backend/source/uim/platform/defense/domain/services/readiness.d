/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.services.readiness;

import std.algorithm.comparison : min;
import uim.platform.defense.domain.entities;
import uim.platform.defense.domain.enumerations;

@safe:

/// Derives a readiness level from the weakest readiness dimension.
struct ReadinessEvaluator {
    static ReadinessStatus evaluate(long personnel, long equipment, long supply, long openMaintenance = 0) pure nothrow {
        auto weakest = min(personnel, equipment, supply);
        // Many open maintenance orders degrade readiness by one level.
        if (openMaintenance > 10) weakest -= 15;
        if (weakest >= 85) return ReadinessStatus.high;
        if (weakest >= 60) return ReadinessStatus.medium;
        if (weakest >= 40) return ReadinessStatus.low;
        return ReadinessStatus.critical;
    }

    static ReadinessStatus evaluate(const ref ReadinessProfile profile) pure nothrow {
        return evaluate(profile.personnelReadyPercent, profile.equipmentReadyPercent,
            profile.supplyReadyPercent, profile.maintenanceOpenCount);
    }
}

unittest {
    assert(ReadinessEvaluator.evaluate(95, 90, 88) == ReadinessStatus.high);
    assert(ReadinessEvaluator.evaluate(95, 70, 88) == ReadinessStatus.medium);
    assert(ReadinessEvaluator.evaluate(95, 90, 88, 12) == ReadinessStatus.medium);
    assert(ReadinessEvaluator.evaluate(10, 90, 88) == ReadinessStatus.critical);
}
