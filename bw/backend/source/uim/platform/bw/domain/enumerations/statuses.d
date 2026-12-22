/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.enumerations.statuses;

@safe:

/// Object version of every warehouse object (BW "M/A" versions):
/// draft (new, never activated) → active (Approve) → revised (changed after activation) → active (Approve);
/// active | revised → obsolete (Approve, final). Only active objects are used at runtime (loads, queries).
enum ObjectStatus {
    draft,
    active,
    revised,
    obsolete
}

// --- Modeling -------------------------------------------------------------------------------------------------

/// Kind of an InfoObject.
enum InfoObjectType {
    characteristic,
    keyFigure,
    unit,
    time,
    technical
}

/// ABAP dictionary data types of InfoObjects.
enum BwDataType {
    character,  /// character string (CHAR)
    numc,       /// numeric text
    dats,       /// date yyyymmdd
    tims,       /// time hhmmss
    curr,       /// currency amount (needs a currency unit)
    quan,       /// quantity (needs a unit of measure)
    dec,        /// packed decimal
    int4,       /// integer
    fltp        /// floating point
}

/// Standard aggregation of a key figure.
enum Aggregation {
    sum,
    min,
    max,
    none
}

/// Type of an advanced DataStore object (aDSO).
enum AdsoType {
    standard,         /// inbound table, active data, change log
    stagingInbound,   /// inbound table only (corporate memory)
    dataMart,         /// optimized for reporting, no activation
    directUpdate      /// written by APIs / planning only
}

/// Kind of a provider queries read from.
enum ProviderType {
    compositeProvider,
    infoCube,
    multiProvider,
    hanaView
}

/// How the part providers of a composite provider are combined.
enum JoinType {
    unionAll,
    innerJoin,
    leftOuterJoin
}

// --- Data integration ----------------------------------------------------------------------------------------

/// Connection type of a data source.
enum SourceType {
    odp,          /// Operational Data Provisioning (SAP ABAP sources)
    sapHana,
    file,
    odata,
    jdbc,
    bwExtractor
}

/// Extraction / update mode.
enum DeltaMethod {
    full,
    delta,
    deltaInit
}

/// Error handling of a data transfer process.
enum ErrorHandling {
    cancel,         /// cancel the request on the first faulty record
    skipRecords,    /// skip faulty records, update the rest
    errorStack      /// write faulty records to the error stack for later correction
}

/// Scheduling of a process chain.
enum ScheduleType {
    manual,
    hourly,
    daily,
    weekly,
    monthly
}

/// Result of the last run of a DTP or process chain, and status of a run log entry.
enum RunStatus {
    never,
    running,
    succeeded,
    warning,
    failed
}

/// Kind of a run log entry.
enum RunType {
    processChain,
    dataTransfer,
    queryExecution
}

// --- Analytics, planning, consumption ------------------------------------------------------------------------

enum QueryKind {
    query,
    workbook,
    kpi
}

enum PlanningType {
    planningModel,
    aggregationLevel,
    planningFunction,
    planningSequence,
    dataSlice
}

enum PlanningFunctionType {
    none,
    copy,
    revaluate,
    deletion,
    distribute,
    formula
}

enum DestinationType {
    databaseTable,
    file,
    thirdParty
}

enum ApiProtocol {
    odataV4,
    odataV2,
    rest,
    ina,
    sql
}

enum ApiVisibility {
    internal,
    partner,
    external
}

/// Restriction operator of an analysis authorization.
enum AuthOperator {
    equals,
    between,
    pattern,
    all
}
