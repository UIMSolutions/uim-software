/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.infrastructure.clients;

import vibe.core.log : logInfo;
import vibe.data.json : Json;
import neko.services.mes.infrastructure.security.random : randomHex;
import neko.services.mes.ports.gateways;

@safe:

/// Default integration adapter: records the trigger in the log and returns a technical reference.
/// Replace with an HTTP client to the execution system (e.g. SAP S/4HANA via SAP Cloud Integration,
/// SAP Analytics Cloud for scenario analytics).
class LoggingIntegrationGateway : IIntegrationGateway {
    string trigger(string process, string tenantId, Json payload) {
        auto reference = process ~ ":" ~ randomHex(4);
        logInfo("integration %s tenant=%s ref=%s", process, tenantId, reference);
        return reference;
    }
}
