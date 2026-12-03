/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.mapper_config_test;

import vibe.data.json;
import uim.software.asset_performance;

@safe unittest { // JSON mapper: keys, enums, lenient input, read-only
    Instruction i; i.version_ = "2.0"; i.priority = InstructionPriority.high;
    auto j = toJson(i);
    assert(j["version"].get!string == "2.0" && j["priority"].get!string == "high" && "version_" !in j);

    string[] errs;
    auto in_ = parseJsonString(`{"priority":"CRITICAL","version":3,"tenantId":"evil","name":"N"}`);
    auto r = fromJson!Instruction(in_, Instruction.init, errs, ["tenantId"]);
    assert(errs.length == 0 && r.priority == InstructionPriority.critical && r.version_ == "3" && r.tenantId == "" && r.name == "N");

    FailureMode fm;
    fm = fromJson!FailureMode(parseJsonString(`{"occurrenceProbability":"4","detectability":7.0,"severity":"nope"}`), fm, errs);
    assert(fm.occurrenceProbability == 4 && fm.detectability == 7 && errs == ["severity:type"]);
}

@safe unittest { // config precedence: defaults < env < VCAP_SERVICES
    auto c = loadConfig(["APM_PORT": "9000", "APM_STORAGE": "sqlite", "APM_SEED_ON_START": "yes"], "/nonexistent");
    assert(c.http.port == 9000 && c.storage.kind == "sqlite" && c.seedOnStart && c.auth.mode == "local");

    auto vcap = `{"xsuaa":[{"credentials":{"xsappname":"apm!t1","verificationkey":"-----BEGIN PUBLIC KEY-----X-----END PUBLIC KEY-----","url":"https://x"}}],
                  "mongodb":[{"credentials":{"uri":"mongodb://db:27017"}}]}`;
    c = loadConfig(["VCAP_SERVICES": vcap, "PORT": "8080"], "/nonexistent");
    assert(c.auth.mode == "xsuaa" && c.auth.xsappname == "apm!t1" && c.storage.kind == "mongodb");
    assert(c.storage.mongoUrl == "mongodb://db:27017" && c.http.port == 8080);

    c = loadConfig(["APM_AUTH_MODE": "hybrid", "VCAP_SERVICES": vcap, "APM_STORAGE": "file"], "/nonexistent");
    assert(c.auth.mode == "hybrid" && c.storage.kind == "file", "explicit env wins over VCAP defaults");

    c = loadConfig(["APM_STORAGE": "oracle"], "/nonexistent");
    assert(c.storage.kind == "memory" && c.warnings.length);
}
