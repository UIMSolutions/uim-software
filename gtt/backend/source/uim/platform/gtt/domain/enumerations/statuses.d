/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.enumerations.statuses;

import std.ascii : isAlphaNum, toLower;

@safe:

enum TransportMode {
    road,
    rail,
    ocean,
    air,
    multimodal
}

/// created → inTransit → delivered → completed; delayed and exception can be resolved; cancelled needs Approve.
enum ShipmentStatus {
    created,
    inTransit,
    delivered,
    completed,
    cancelled,
    delayed,
    exception
}

enum DeliveryType {
    inbound,
    outbound
}

/// created → dispatched → inTransit → received → confirmed (final).
enum DeliveryStatus {
    created,
    dispatched,
    inTransit,
    received,
    confirmed,
    cancelled,
    exception
}

/// created → confirmed → shipped → received → invoiced (final).
enum PurchaseOrderStatus {
    created,
    confirmed,
    shipped,
    received,
    invoiced,
    cancelled,
    exception
}

/// accepted → picking → packing → shipped → delivered (final).
enum SalesOrderStatus {
    accepted,
    picking,
    packing,
    shipped,
    delivered,
    cancelled,
    exception
}

enum EventType {
    locationUpdate,
    statusChange,
    milestoneCompletion,
    exception,
    sensorReading,
    departure,
    arrival,
    goodsIssue,
    goodsReceipt,
    proofOfDelivery
}

/// Result of the correlation: processed (object found), correlated (also part of a tracked process),
/// error (object unknown; matched automatically as soon as it is created).
enum EventStatus {
    created,
    processed,
    correlated,
    error
}

/// What a tracking event or a tracking model refers to.
enum TrackedObjectType {
    shipment,
    delivery,
    purchaseOrder,
    salesOrder,
    trackedProcess
}

enum ProcessType {
    shipmentTracking,
    deliveryMonitoring,
    poFulfillment,
    soFulfillment,
    endToEnd
}

/// initiated → inProgress → completed (final); exception can be resolved.
enum ProcessStatus {
    initiated,
    inProgress,
    completed,
    exception,
    cancelled
}

enum LocationType {
    plant,
    warehouse,
    distributionCenter,
    port,
    terminal,
    customerSite,
    supplierSite,
    crossDock
}

/// draft → active (Approve) ↔ deprecated.
enum ModelStatus {
    draft,
    active,
    deprecated_
}

/// Spelling-independent form of a name: "In Transit", "in-transit" and "inTransit" are the same.
string normalized(string s) pure nothrow {
    string result;
    foreach (char c; s)
        if (c.isAlphaNum) result ~= c.toLower;
    return result;
}

/// Looks up an enum member independent of case and separators.
bool tryEnum(E)(string text, out E value) pure if (is(E == enum)) {
    import std.traits : EnumMembers;

    immutable wanted = normalized(text);
    if (!wanted.length) return false;
    static foreach (i, m; EnumMembers!E)
        if (normalized(__traits(identifier, EnumMembers!E[i])) == wanted) {
            value = m;
            return true;
        }
    return false;
}

unittest {
    ShipmentStatus s;
    assert(tryEnum("in transit", s) && s == ShipmentStatus.inTransit);
    assert(tryEnum("DELIVERED", s) && s == ShipmentStatus.delivered);
    assert(!tryEnum("nowhere", s) && !tryEnum("", s));
    ModelStatus m;
    assert(tryEnum("deprecated", m) && m == ModelStatus.deprecated_);
}
