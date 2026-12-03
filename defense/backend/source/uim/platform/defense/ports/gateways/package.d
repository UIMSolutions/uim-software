/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.ports.gateways;

import vibe.data.json : Json;

@safe:

/// Driven port: downstream S/4HANA processes (purchasing, plant maintenance, budgeting).
/// The default adapter only records the trigger; a real adapter calls the destination.
interface IDownstreamGateway {
    /// Returns a technical reference of the triggered downstream document.
    string trigger(string process, string tenantId, Json payload);
}
