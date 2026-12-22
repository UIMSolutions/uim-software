/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.mappers;

import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.dtos.entity_json : fromRecord, toJson;

@safe:

/// Converts a domain object into its storage record.
Json toRecord(T)(const ref T value) {
    return toJson(value);
}

/// Converts a storage record back into the domain object (unknown fields are ignored,
/// missing fields keep their defaults, which keeps old records readable after schema changes).
T toDomain(T)(Json record) {
    return fromRecord!T(record);
}
