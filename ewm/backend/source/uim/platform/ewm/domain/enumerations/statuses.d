/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.enumerations.statuses;

@safe:

/// Warehouse number lifecycle. A blocked or closed warehouse freezes all of its objects.
enum WarehouseStatus {
    planned,
    active,
    blocked,    /// temporarily no warehouse activity (e.g. inventory, incident)
    closed
}

/// Storage bin blocking indicators (putaway / stock removal).
enum BinStatus {
    available,
    blockedPutaway,   /// no stock may be placed into the bin
    blockedRemoval,   /// no stock may be taken from the bin
    blocked,          /// neither putaway nor removal
    inactive
}

/// Physical role of a storage bin in the warehouse layout.
enum BinCategory {
    rack,
    bulk,
    fixedBin,
    staging,    /// goods receipt / goods issue staging area
    door        /// loading door
}

/// Warehouse product master status.
enum ProductStatus {
    active,
    blocked,
    discontinued
}

/// Stock type of a quant.
enum StockStatus {
    unrestricted,
    qualityInspection,
    blocked,
    inTransit
}

/// Handling unit (pallet, box, container) lifecycle.
enum HandlingUnitStatus {
    created,
    packed,
    stored,
    loaded,
    shipped
}

/// Inbound delivery: notification → arrival at the door → unloading → goods receipt → putaway.
enum InboundStatus {
    planned,
    arrived,
    unloading,
    received,          /// goods receipt posted
    putawayCompleted,  /// all putaway tasks confirmed
    cancelled
}

/// Outbound delivery: picking → packing → loading → goods issue (requires the Approve scope).
enum OutboundStatus {
    created,
    picking,
    picked,
    packed,
    loaded,
    goodsIssued,
    cancelled
}

/// Warehouse task (the executable stock movement).
enum TaskStatus {
    open,
    inProcess,
    confirmed,
    cancelled
}

/// Warehouse process type of a task.
enum ProcessType {
    putaway,
    picking,
    replenishment,
    internalMove
}

/// Warehouse resource (worker or equipment that executes tasks).
enum ResourceType {
    worker,
    forklift,
    reachTruck,
    pickingCart,
    conveyor
}

enum ResourceStatus {
    available,
    busy,
    offline,
    maintenance
}

/// Physical inventory document: planned → counted → posted (difference posting requires the Approve scope).
enum CountStatus {
    planned,
    counted,
    posted,
    cancelled
}

enum Priority {
    low,
    medium,
    high,
    urgent
}
