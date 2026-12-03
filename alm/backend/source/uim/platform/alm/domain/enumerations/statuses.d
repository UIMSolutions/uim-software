/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.alm.domain.enumerations.statuses;

@safe:

/// Lifecycle stage of a solution (SAP Cloud ALM: discover → prepare → explore → realize → deploy → run).
enum SolutionStage {
    explore,
    design,
    build,
    test,
    deploy,
    run,
    retire
}

enum ProjectStatus {
    planned,
    active,
    blocked,
    completed,
    cancelled
}

enum TaskStatus {
    backlog,
    ready,
    inProgress,
    blocked,
    done,
    cancelled
}

enum TestPlanStatus {
    draft,
    scheduled,
    executing,
    completed,
    archived
}

enum TestCaseStatus {
    draft,
    ready,
    executing,
    passed,
    failed,
    obsolete
}

enum DefectStatus {
    new_,
    triaged,
    inProgress,
    fixed,
    closed,
    deferred
}

/// Release lifecycle; "approved" is the quality gate that requires the Approve scope.
enum ReleaseStatus {
    draft,
    planned,
    inTest,
    approved,
    deployed,
    rolledBack,
    archived
}

enum DeploymentStatus {
    scheduled,
    running,
    succeeded,
    failed,
    reverted
}

enum EnvironmentStatus {
    available,
    degraded,
    maintenance,
    down,
    decommissioned
}

enum AlertStatus {
    open,
    acknowledged,
    resolved,
    closed
}

/// Severity of defects and alerts, ordered from least to most severe.
enum Severity {
    low,
    medium,
    high,
    critical
}

enum Priority {
    low,
    medium,
    high,
    urgent
}

enum RiskLevel {
    low,
    moderate,
    high,
    severe
}

enum EnvironmentType {
    dev,
    test,
    qa,
    preprod,
    prod,
    training
}
