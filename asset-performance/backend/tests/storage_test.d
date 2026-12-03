/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.storage_test;

import std.file : tempDir, rmdirRecurse, exists;
import std.path : buildPath;
import std.process : environment;
import vibe.data.json;
import uim.software.asset_performance;
import uim.software.asset_performance.infrastructure.security.random : randomHex;

/// Contract every IDocumentStorage adapter must satisfy.
void storageContract(IDocumentStorage s) @safe {
    immutable col = "contract-" ~ randomHex(3);
    assert(s.ping());
    assert(s.get(col, "t1", "a").type == Json.Type.undefined);
    s.put(col, "t1", "a", Json(["name": Json("A"), "n": Json(1)]));
    s.put(col, "t1", "b", Json(["name": Json("B")]));
    s.put(col, "t2", "a", Json(["name": Json("Other tenant")]));
    assert(s.get(col, "t1", "a")["name"].get!string == "A");
    assert(s.list(col, "t1").length == 2 && s.list(col, "t2").length == 1 && s.listAll(col).length == 3);

    s.put(col, "t1", "a", Json(["name": Json("A2")])); // upsert
    assert(s.get(col, "t1", "a")["name"].get!string == "A2" && s.list(col, "t1").length == 2);

    auto doc = s.get(col, "t1", "b");
    doc["name"] = "mutated"; // returned documents must be copies
    assert(s.get(col, "t1", "b")["name"].get!string == "B");

    assert(s.remove(col, "t1", "a") && !s.remove(col, "t1", "a"));
    assert(s.list(col, "t1").length == 1 && s.get(col, "t2", "a").type == Json.Type.object);
}

@safe unittest { storageContract(new MemoryDocumentStorage()); }

@trusted unittest {
    auto dir = buildPath(tempDir, "apm-file-" ~ randomHex(4));
    scope (exit) if (exists(dir)) rmdirRecurse(dir);
    storageContract(new FileDocumentStorage(dir));
    // persistence across instances
    auto a = new FileDocumentStorage(dir);
    a.put("equipment", "t", "x", Json(["name": Json("persisted")]));
    assert(new FileDocumentStorage(dir).get("equipment", "t", "x")["name"].get!string == "persisted");
}

@trusted unittest {
    storageContract(new SqliteDocumentStorage(":memory:"));
}

@trusted unittest { // opt-in: APM_TEST_MONGO_URL=mongodb://127.0.0.1:27017
    auto url = environment.get("APM_TEST_MONGO_URL", "");
    if (url.length) storageContract(new MongoDocumentStorage(url, "uim_apm_test"));
}

@trusted unittest { // opt-in: APM_TEST_POSTGRES_URL=postgresql://user:pw@localhost/db
    auto url = environment.get("APM_TEST_POSTGRES_URL", "");
    if (url.length) storageContract(new PostgresDocumentStorage(url));
}

@safe unittest { // repository round trip incl. enums, ints, arrays
    auto repo = new DocumentRepository!Model(new MemoryDocumentStorage());
    Model m; m.id = "m1"; m.tenantId = "t"; m.name = "Pump"; m.category = ModelCategory.rotating;
    m.version_ = "1.2"; m.isPublished = true; m.supportedIndicators = ["vibration", "rpm"];
    repo.save(m);
    Model back;
    assert(repo.tryFind("t", "m1", back) && back == m);
    assert(repo.count("t") == 1 && repo.findAll("x").length == 0);
}
