/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.infrastructure.clients;

import std.string : toUpper;
import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.etd.domain;
import uim.platform.etd.infrastructure.security.random : randomHex;
import uim.platform.etd.ports.gateways;

@safe:

/// Default integration adapter: records the trigger in the log and returns a technical reference.
/// Replace with an HTTP client to the ITSM / SOAR destination (e.g. ServiceNow
/// Security Incident Response, a SOAR webhook).
class LoggingIntegrationGateway : IIntegrationGateway {
    string trigger(string process, string tenantId, Json payload) {
        auto reference = process ~ ":" ~ randomHex(4);
        logInfo("integration %s tenant=%s ref=%s", process, tenantId, reference);
        return reference;
    }
}

/// Default threat intelligence adapter: acknowledges the indicator with a generated reference.
/// Replace with a STIX/TAXII or MISP client.
class StubThreatIntelGateway : IThreatIntelGateway {
    ThreatIntelResult sync(const ref ThreatIndicator indicator) {
        ThreatIntelResult r;
        if (!indicator.value.length) {
            r.message = "indicator value is empty";
            return r;
        }
        r.success = true;
        r.externalRef = "TI-" ~ randomHex(6).toUpper;
        r.message = "synchronized";
        logInfo("threat-intel sync %s %s ref=%s", indicator.id, indicator.value, r.externalRef);
        return r;
    }
}
