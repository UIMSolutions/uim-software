/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.integration;

import uim.platform.bw.domain.entities.base;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.types;

@safe:

/// Source of data: an extractor / ODP context of a source system, a HANA view, a file or an OData service.
struct DataSource {
    enum entitySet = "data-sources";
    enum collection = "bw_data_sources";
    enum icon = "sap-icon://database";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column string sourceSystem;    /// logical system, e.g. S4HCLNT100
    @Column SourceType sourceType = SourceType.odp;
    @Column DeltaMethod deltaMethod = DeltaMethod.full;
    string endpoint;                          /// ODP context / view / path / URL
    @Column string owner;
    @System @DateTimeValue string lastExtractedAt;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Field mapping and rules from a data source to an aDSO.
struct Transformation {
    enum entitySet = "transformations";
    enum collection = "bw_transformations";
    enum icon = "sap-icon://process";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column @Ref("data-sources") string sourceId;
    @Required @Column @Ref("adsos") string targetId;
    @Range(0, 10_000) long ruleCount;
    @LongText string startRoutine;
    @LongText string endRoutine;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Data transfer process (DTP): executes a transformation and loads the data into the target.
struct DataTransferProcess {
    enum entitySet = "data-transfer-processes";
    enum collection = "bw_dtps";
    enum icon = "sap-icon://journey-arrive";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column @Ref("transformations") string transformationId;
    @Column DeltaMethod extractionMode = DeltaMethod.delta;
    @Range(1, 10_000_000) long packageSize = 50_000;
    ErrorHandling errorHandling = ErrorHandling.errorStack;
    string filter;                            /// selection, e.g. 0CALYEAR = 2026
    @System @Column RunStatus lastRunStatus = RunStatus.never;
    @System @DateTimeValue string lastRunAt;
    @System long lastRecords;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Process chain: scheduled sequence of DTPs (loads), run by the scheduler or on demand.
struct ProcessChain {
    enum entitySet = "process-chains";
    enum collection = "bw_process_chains";
    enum icon = "sap-icon://chain-link";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Column ScheduleType schedule = ScheduleType.manual;
    string startTime = "02:00";               /// hh:mm (UTC) of daily / weekly / monthly runs
    string[] steps;                           /// ids of the data transfer processes, in run order
    string notifyUser;                        /// username informed about failed runs (besides the integrators)
    @System @Column RunStatus lastRunStatus = RunStatus.never;
    @System @DateTimeValue string lastRunAt;
    @System @DateTimeValue string nextRunAt;
    @System long runCount;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Data flow: documents the lineage source → transformation → DTP → aDSO and the process chain that loads it.
struct DataFlow {
    enum entitySet = "data-flows";
    enum collection = "bw_data_flows";
    enum icon = "sap-icon://org-chart";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    mixin WarehouseName;
    @Column @Ref("data-sources") string sourceId;
    @Ref("transformations") string transformationId;
    @Ref("data-transfer-processes") string dtpId;
    @Column @Ref("adsos") string targetId;
    @Ref("process-chains") string processChainId;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Run log (monitor): one entry per process chain run, data transfer and query execution. Written by the system;
/// entries are evidence and never change once finished.
struct RunLog {
    enum entitySet = "run-logs";
    enum collection = "bw_run_logs";
    enum icon = "sap-icon://activity-items";
    enum editScope = Scope.Integrate;

    mixin EntityKey;
    @Required @Column string runNumber;       /// RUN-000001
    @Column RunType runType = RunType.processChain;
    @Column string objectName;                /// technical name of the executed object
    string objectSet;
    string objectId;
    @Ref("run-logs") string parentRunId;      /// chain run of a DTP step
    @DateTimeValue string startedAt;
    @Column @DateTimeValue string finishedAt;
    @Column long durationMs;
    @Column long records;
    string message;
    @Column RunStatus status = RunStatus.running;
    mixin AuditTrail;
}
