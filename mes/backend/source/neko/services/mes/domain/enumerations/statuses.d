/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.enumerations.statuses;

@safe:

/// Work center (production line, machine group, test bench) availability.
enum WorkCenterStatus {
    active,
    maintenance,   /// planned or corrective maintenance: no operation may start
    blocked,       /// e.g. safety incident: no operation may start or be confirmed
    retired
}

/// Category of a work center.
enum WorkCenterCategory {
    assembly,
    machining,
    processing,   /// process industry: mixing, filling, curing
    packaging,
    testing
}

/// Material master status. Blocked materials cannot be released to production.
enum MaterialStatus {
    active,
    blocked,
    discontinued
}

/// Material type.
enum MaterialType {
    finished,
    semiFinished,
    raw,
    packaging
}

/// Production order: created → released (Approve) → inProcess → completed (completion gate) → closed (Approve).
enum OrderStatus {
    created,
    released,      /// released to the shop floor
    inProcess,     /// first operation started or first confirmation posted
    onHold,        /// interrupted, e.g. by a material shortage or a quality problem
    completed,     /// all operations done, completion gate passed; the output batch is created
    closed,        /// technically complete, no further postings
    cancelled
}

/// Operation (production step, SFC step): queued → active ⇄ onHold → completed.
enum OperationStatus {
    queued,
    active,
    onHold,
    completed,
    cancelled
}

/// Production confirmation (yield / scrap / activity posting). A reversal requires the Approve scope.
enum ConfirmationStatus {
    posted,
    reversed
}

/// Goods issue of a component batch to a production order (genealogy). A reversal requires the Approve scope.
enum ConsumptionStatus {
    posted,
    reversed
}

/// Batch: produced batches start in qualityHold; the batch release (Approve) makes them usable.
enum BatchStatus {
    qualityHold,
    released,
    blocked,
    consumed   /// remaining quantity is zero
}

/// Quality inspection lot: planned → inInspection → recorded → accepted / rejected (usage decision, Approve).
enum InspectionStatus {
    planned,
    inInspection,
    recorded,
    accepted,
    rejected,
    cancelled
}

/// Inspection type (SAP QM inspection type).
enum InspectionType {
    incoming,
    firstArticle,
    inProcess,
    finalInspection
}

/// Nonconformance (quality notification): open → underReview → dispositioned (Approve) → closed.
enum NonconformanceStatus {
    open,
    underReview,
    dispositioned,
    closed,
    cancelled
}

enum Severity {
    minor,
    major,
    critical
}

/// Decision about nonconforming material (material review board).
enum Disposition {
    none,
    useAsIs,
    rework,
    scrap,
    returnToVendor
}

/// Downtime event of a work center: open while the line stands, closed when it runs again.
enum DowntimeStatus {
    open,
    closed
}

/// Downtime reason category (OEE loss category).
enum DowntimeReason {
    breakdown,
    setup,
    materialShortage,
    qualityIssue,
    plannedMaintenance,
    noOperator
}

enum Priority {
    low,
    medium,
    high,
    urgent
}
