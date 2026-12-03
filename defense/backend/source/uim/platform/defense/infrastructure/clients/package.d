module uim.platform.defense.infrastructure.clients;

import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.defense.infrastructure.security.random : randomHex;
import uim.platform.defense.ports.gateways;

@safe:

/// Default downstream adapter: records the trigger in the log and returns a technical reference.
/// Replace with an HTTP client to the S/4HANA destination (purchasing, plant maintenance, budgeting).
class LoggingDownstreamGateway : IDownstreamGateway {
    string trigger(string process, string tenantId, Json payload) {
        auto reference = process ~ ":" ~ randomHex(4);
        logInfo("downstream %s tenant=%s ref=%s", process, tenantId, reference);
        return reference;
    }
}
