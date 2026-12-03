/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.enumerations.statuses;

@safe:

enum MissionStatus {
    planned,
    preparing,
    ready,
    deploying,
    inOperation,
    redeploying,
    disconnected,
    syncing,
    completed,
    cancelled
}

enum ExerciseStatus {
    planned,
    scheduled,
    running,
    completed,
    cancelled
}

enum ContingentStatus {
    available,
    preparing,
    deployed,
    redeploying,
    disconnected,
    maintenance
}

/// Readiness level, ordered from best to worst.
enum ReadinessStatus {
    high,
    medium,
    low,
    critical
}

enum RedeploymentStatus {
    requested,
    approved,
    executing,
    completed,
    cancelled
}

enum MaintenanceTaskStatus {
    planned,
    scheduled,
    inProgress,
    completed,
    cancelled
}

enum BudgetTriggerStatus {
    requested,
    approved,
    executed,
    failed,
    cancelled
}

enum OfflineSyncStatus {
    pending,
    synced,
    conflict,
    failed
}

enum Priority {
    low,
    medium,
    high,
    urgent
}

enum TransportMode {
    road,
    rail,
    air,
    sea,
    multimodal
}

enum SyncAction {
    create,
    update,
    remove
}
