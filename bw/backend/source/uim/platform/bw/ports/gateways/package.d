/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.ports.gateways;

import vibe.data.json : Json;

@safe:

/// Driven port: downstream systems (SAP S/4HANA, SAP Analytics Cloud, data marketplaces, ticketing).
/// The default adapter only records the trigger; a real adapter calls the destination.
interface IIntegrationGateway {
    /// Triggers an external process (e.g. "chain-failure-ticket", "sac-model-refresh") and returns its technical reference.
    string trigger(string process, string tenantId, Json payload);
}

/// Query request handed to the analytic engine.
struct QueryExecution {
    string queryId;
    string technicalName;      /// technical name of the query
    string providerName;       /// technical name of the provider it reads
    string rows;
    string columns;
    string language = "EN";
    string[string] variables;
}

/// Driven port: analytic engine executing BW queries (a remote BW / HANA runtime, or the built-in simulation).
interface IQueryRuntime {
    /// "simulated" or "remote".
    string kind() const;
    /// Executes the query and returns { columns: [...], rows: [{...}], meta: {...} }. Throws on transport errors.
    Json execute(QueryExecution request);
}
