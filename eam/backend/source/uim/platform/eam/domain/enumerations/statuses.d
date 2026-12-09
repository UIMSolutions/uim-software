/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.enumerations.statuses;

@safe:

// --- Technical objects -------------------------------------------------------------------------------------------

/// Kind of a functional location in the location hierarchy (plant → building → line → station …).
enum FunctionalLocationType {
    plant,
    building,
    floor,
    room,
    area,
    line,
    station,
    zone
}

/// Functional location. Decommissioned locations take no new equipment, notifications or orders (final).
enum FunctionalLocationStatus {
    active,
    underConstruction,
    inactive,
    decommissioned
}

/// Equipment category (SAP PM equipment categories).
enum EquipmentCategory {
    machine,
    vehicle,
    tool,
    instrument,
    electricalEquipment,
    productionResource,
    itAsset,
    building
}

/// Equipment (physical asset). `inMaintenance` is set by the system while a corrective order is in progress;
/// decommissioning is a supervisor decision and final.
enum EquipmentStatus {
    active,
    inMaintenance,
    reserved,
    inStorage,
    inactive,
    decommissioned
}

/// ABC indicator: impact of a failure on safety, environment and production.
enum Criticality {
    low,
    medium,
    high
}

// --- Organization ----------------------------------------------------------------------------------------------

/// Kind of a maintenance work center.
enum WorkCenterCategory {
    workshop,
    crew,
    laboratory,
    external,
    subcontractor
}

/// Work center. Inactive work centers take no new orders.
enum WorkCenterStatus {
    active,
    inactive
}

// --- Spare parts -----------------------------------------------------------------------------------------------

/// Item of an equipment bill of material (spare part). Obsolete items are kept for history.
enum BomItemStatus {
    active,
    obsolete
}

// --- Notifications and orders -------------------------------------------------------------------------------------

/// Maintenance notification type (SAP PM M1 / M2 / M3 …).
enum NotificationType {
    malfunction,
    maintenanceRequest,
    activityReport,
    breakdown,
    safetyHazard
}

/// Maintenance notification: outstanding → inProcess (an order exists) → completed; postponed / cancelled.
enum NotificationStatus {
    outstanding,
    inProcess,
    postponed,
    completed,
    cancelled
}

/// Priority of notifications, orders and plan items (SAP PM 1 – 4).
enum Priority {
    veryHigh,
    high,
    medium,
    low
}

/// Maintenance order type (SAP PM PM01 corrective, PM02 preventive, …).
enum OrderType {
    corrective,
    preventive,
    predictive,
    emergency,
    overhaul,
    inspection,
    calibration
}

/// Maintenance order: created → released (Approve) → inProgress → completed (technically complete)
/// → closed (Approve, business completion). Cancel before work started.
enum OrderStatus {
    created,
    released,
    inProgress,
    completed,
    closed,
    cancelled
}

// --- Preventive maintenance --------------------------------------------------------------------------------------

/// Maintenance strategy of a plan.
enum PlanCategory {
    timeBased,
    performanceBased,
    conditionBased,
    multiCounter
}

/// Maintenance plan: active plans are scheduled; suspended plans are skipped; completed plans are final.
enum PlanStatus {
    active,
    suspended,
    completed
}

/// Unit of a maintenance cycle. Calendar units are scheduled automatically; counter units (operating hours,
/// kilometers) are due when the counter reading is entered.
enum CycleUnit {
    days,
    weeks,
    months,
    years,
    operatingHours,
    kilometers
}

/// Maintenance item of a plan (technical object + task list + work center).
enum ItemStatus {
    active,
    inactive
}

// --- Platform -----------------------------------------------------------------------------------------------------

/// Tenant (customer) of the multi-tenant service. Suspended tenants cannot sign in or call the API.
enum TenantStatus {
    active,
    suspended
}
