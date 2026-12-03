module uim.platform.defense.ports.gateways;

import vibe.data.json : Json;

@safe:

/// Driven port: downstream S/4HANA processes (purchasing, plant maintenance, budgeting).
/// The default adapter only records the trigger; a real adapter calls the destination.
interface IDownstreamGateway {
    /// Returns a technical reference of the triggered downstream document.
    string trigger(string process, string tenantId, Json payload);
}
