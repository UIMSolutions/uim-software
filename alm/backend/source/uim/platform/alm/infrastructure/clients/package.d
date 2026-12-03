/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.infrastructure.clients;

import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.alm.infrastructure.security.random : randomHex;
import uim.platform.alm.ports.gateways;

@safe:

/// Default integration adapter: records the trigger in the log and returns a technical reference.
/// Replace with an HTTP client to the CI/CD or ITSM destination (e.g. SAP Continuous Integration and
/// Delivery, SAP Cloud ALM operations, ServiceNow).
class LoggingIntegrationGateway : IIntegrationGateway {
    string trigger(string process, string tenantId, Json payload) {
        auto reference = process ~ ":" ~ randomHex(4);
        logInfo("integration %s tenant=%s ref=%s", process, tenantId, reference);
        return reference;
    }
}
