/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.ports.gateways;

import vibe.data.json : Json;
import uim.platform.etd.domain;

@safe:

/// Driven port: external security tools (ITSM ticketing, SOAR playbooks, chat notifications).
/// The default adapter only records the trigger; a real adapter calls the destination.
interface IIntegrationGateway {
    /// Triggers an external process (e.g. "itsm-incident", "soar-playbook") and returns its technical reference.
    string trigger(string process, string tenantId, Json payload);
}

/// Result of a threat intelligence lookup.
struct ThreatIntelResult {
    bool success;
    string externalRef;    /// reference of the indicator in the threat intelligence platform
    long confidence = -1;  /// confidence reported by the feed (0..100), -1 = unknown
    string message;
}

/// Driven port: threat intelligence platform (MISP, OpenCTI, STIX/TAXII feeds, SAP ETD threat intel).
interface IThreatIntelGateway {
    ThreatIntelResult sync(const ref ThreatIndicator indicator);
}
