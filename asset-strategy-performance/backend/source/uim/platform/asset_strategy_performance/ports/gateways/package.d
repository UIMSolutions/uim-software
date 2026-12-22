/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.ports.gateways;

import vibe.data.json : Json;

@safe:

/// Driven port: execution and analytics systems (SAP S/4HANA, SAP Analytics Cloud, partner portals).
/// The default adapter only records the trigger; a real adapter calls the destination.
interface IIntegrationGateway {
    /// Triggers an external process (e.g. "s4-plan-release", "s4-order-confirmation") and returns its technical reference.
    string trigger(string process, string tenantId, Json payload);
}
