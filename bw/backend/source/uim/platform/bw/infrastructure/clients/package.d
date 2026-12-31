/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.infrastructure.clients;

import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.bw.infrastructure.security.random : randomHex;
import uim.platform.bw.ports.gateways;

public import uim.platform.bw.infrastructure.clients.query_runtime;

@safe:

/// Default integration adapter: records the trigger in the log and returns a technical reference.
/// Replace with an HTTP client to the downstream system (e.g. a ticketing system for failed loads,
/// SAP Analytics Cloud for model refreshes).
class LoggingIntegrationGateway : IIntegrationGateway {
    string trigger(string process, string tenantId, Json payload) {
        auto reference = process ~ ":" ~ randomHex(4);
        logInfo("integration %s tenant=%s ref=%s", process, tenantId, reference);
        return reference;
    }
}
