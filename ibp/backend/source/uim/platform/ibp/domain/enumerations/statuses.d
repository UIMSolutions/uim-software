/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.enumerations.statuses;

@safe:

/// Planning area lifecycle: the model (time buckets, units, horizon) all plans of the area share.
enum PlanningAreaStatus {
    draft,
    active,
    locked,     /// frozen horizon: plans of the area may still be read, period-end close running
    retired
}

/// Monthly sales & operations planning cycle. Steps follow the S&OP process in order;
/// "closed" is the executive sign-off and requires the Approve scope.
enum SopStep {
    productReview,
    demandReview,
    supplyReview,
    reconciliation,
    executiveReview,
    closed
}

/// Lifecycle of demand, supply and inventory plans: consensus is reached in review,
/// "approved" is the planning sign-off (Approve scope), "released" hands the plan to execution (SAP S/4HANA).
enum PlanStatus {
    draft,
    inReview,
    approved,
    released,
    archived
}

/// Order-based response planning (supply orchestration of sales orders).
enum ResponseStatus {
    open,
    simulated,
    confirmed,
    partiallyConfirmed,
    rejected,
    released
}

/// What-if scenario: adopting a scenario changes the plan of record and requires the Approve scope.
enum ScenarioStatus {
    draft,
    simulated,
    underReview,
    adopted,
    discarded
}

/// Collaboration workspace with internal teams, suppliers or customers.
enum WorkspaceStatus {
    open,
    inDiscussion,
    agreed,
    closed
}

/// Time granularity of a planning area.
enum TimeBucket {
    day,
    week,
    month,
    quarter
}

/// Partner of a collaboration workspace.
enum PartnerType {
    internal,
    supplier,
    customer,
    logistics
}

enum Priority {
    low,
    medium,
    high,
    urgent
}

/// How a supply plan is fulfilled.
enum SupplyType {
    production,
    procurement,
    transfer,
    subcontracting
}
