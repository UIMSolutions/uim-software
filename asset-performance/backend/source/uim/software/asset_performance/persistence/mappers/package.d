/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.mappers;

import vibe.data.json;
import uim.software.asset_performance.persistence.records;
import uim.software.asset_performance.infrastructure.serialization;

@safe:

/// Entity <-> stored JSON document.
Json toDocument(T)(in T entity) { return toJson(entity); }

T fromDocument(T)(Json document) { return fromJson!T(document); }

/// Stored row -> JSON document.
Json toDocument(in DocumentRecord record) @trusted {
    return parseJsonString(record.body);
}

DocumentRecord toRecord(string collection, string tenant, string id, Json document) {
    return DocumentRecord(collection, tenant, id, document.toString(), null);
}
