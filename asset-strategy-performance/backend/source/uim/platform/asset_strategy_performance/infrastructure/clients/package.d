/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.infrastructure.clients;

import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.infrastructure.security.random : randomHex;
import uim.platform.asset_strategy_performance.ports.gateways;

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
