/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.services.tracking_engine;

import std.algorithm.searching : canFind;
import std.string : strip;
import std.typecons : Nullable, nullable;
import uim.platform.gtt.domain.entities;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.services.status_policy;
import uim.platform.gtt.domain.services.validator;
import uim.platform.gtt.domain.types;

@safe:

/// What tracking events mean for the tracked documents (pure functions, no repositories).
struct TrackingEngine {
    /// Status a document should move to because of an event; null if the event does not imply one.
    static Nullable!(typeof(T.status)) targetStatus(T)(const ref T doc, const ref TrackingEvent e) {
        alias S = typeof(T.status);
        alias Result = Nullable!S;
        if (e.eventType == EventType.exception) return Result(S.exception);
        if (e.eventType == EventType.statusChange) {
            S named;
            // decisions (e.g. a cancellation) are never made by an event
            if (tryEnum(e.milestone, named) && !StatusPolicy.needsApproval(named)) return Result(named);
            return Result.init;
        }
        static if (is(T == Shipment)) {
            switch (e.eventType) {
            case EventType.departure: return Result(S.inTransit);
            case EventType.locationUpdate: return doc.status == S.created ? Result(S.inTransit) : Result.init;
            case EventType.arrival: return atDestination(doc, e) ? Result(S.delivered) : Result.init;
            case EventType.proofOfDelivery: return Result(S.delivered);
            default: return Result.init;
            }
        } else static if (is(T == Delivery)) {
            switch (e.eventType) {
            case EventType.goodsIssue: return Result(S.dispatched);
            case EventType.departure: return Result(S.inTransit);
            case EventType.goodsReceipt: return Result(S.received);
            case EventType.arrival: return e.locationId.length && atDestination(doc, e) ? Result(S.received) : Result.init;
            case EventType.proofOfDelivery: return Result(S.confirmed);
            default: return Result.init;
            }
        } else static if (is(T == PurchaseOrder)) {
            switch (e.eventType) {
            case EventType.goodsIssue, EventType.departure: return Result(S.shipped);
            case EventType.goodsReceipt: return Result(S.received);
            default: return Result.init;
            }
        } else static if (is(T == SalesOrder)) {
            switch (e.eventType) {
            case EventType.goodsIssue, EventType.departure: return Result(S.shipped);
            case EventType.goodsReceipt, EventType.proofOfDelivery: return Result(S.delivered);
            default: return Result.init;
            }
        } else
            return Result.init;
    }

    /// Applies an event to a document. Events may arrive late or out of order: an older event still fills in
    /// missing facts (e.g. the departure time), but only the latest one moves the status and the location.
    /// Returns false if nothing changed. Finished documents are never touched.
    static bool apply(T)(ref T doc, const ref TrackingEvent e) {
        if (StatusPolicy.isTerminal(doc.status)) return false;
        const T before = doc;
        immutable latest = !doc.lastEventAt.length || isoToUnix(e.eventTimestamp) >= isoToUnix(doc.lastEventAt);
        recordFacts(doc, e);
        if (latest) {
            doc.lastEventAt = e.eventTimestamp;
            if (e.locationId.length) doc.lastLocationId = e.locationId;
            auto target = targetStatus(doc, e);
            if (!target.isNull && StatusPolicy.allowed(doc.status, target.get)) doc.status = target.get;
        }
        return doc != before;
    }

    /// Dates and references an event proves.
    private static void recordFacts(T)(ref T doc, const ref TrackingEvent e) {
        immutable date = e.eventTimestamp.length >= 10 ? e.eventTimestamp[0 .. 10] : "";
        static if (is(T == Shipment)) {
            if (e.eventType == EventType.departure && !doc.actualDeparture.length) doc.actualDeparture = e.eventTimestamp;
            if ((e.eventType == EventType.arrival && atDestination(doc, e) || e.eventType == EventType.proofOfDelivery)
                    && !doc.actualArrival.length)
                doc.actualArrival = e.eventTimestamp;
        } else static if (is(T == Delivery)) {
            if ((e.eventType == EventType.goodsReceipt || e.eventType == EventType.proofOfDelivery) && !doc.actualDate.length)
                doc.actualDate = date;
            if (e.eventType == EventType.proofOfDelivery && !doc.proofOfDelivery.length) doc.proofOfDelivery = e.id;
        } else static if (is(T == PurchaseOrder)) {
            if (e.eventType == EventType.goodsReceipt && !doc.actualDeliveryDate.length) doc.actualDeliveryDate = date;
        } else static if (is(T == SalesOrder)) {
            if ((e.eventType == EventType.goodsReceipt || e.eventType == EventType.proofOfDelivery) && !doc.actualDeliveryDate.length)
                doc.actualDeliveryDate = date;
        }
    }

    /// An arrival without a location, or for a document without a destination, counts as the final arrival.
    private static bool atDestination(T)(const ref T doc, const ref TrackingEvent e) {
        return !e.locationId.length || !doc.destinationLocationId.length || e.locationId == doc.destinationLocationId;
    }

    /// True once the goods have arrived (or the document was cancelled): it can no longer become overdue.
    static bool arrived(T)(const ref T doc) {
        alias S = typeof(T.status);
        static if (is(T == Shipment)) return [S.delivered, S.completed, S.cancelled].canFind(doc.status);
        else static if (is(T == Delivery)) return [S.received, S.confirmed, S.cancelled].canFind(doc.status);
        else static if (is(T == PurchaseOrder)) return [S.received, S.invoiced, S.cancelled].canFind(doc.status);
        else return [S.delivered, S.cancelled].canFind(doc.status);
    }

    /// Planned arrival of a document.
    static string plannedOf(T)(const ref T doc) {
        static if (is(T == Shipment)) return doc.plannedArrival;
        else static if (is(T == Delivery)) return doc.plannedDate;
        else static if (is(T == PurchaseOrder)) return doc.expectedDeliveryDate;
        else return doc.requestedDeliveryDate;
    }

    /// Document number.
    static string numberOf(T)(const ref T doc) {
        static if (is(T == Shipment)) return doc.shipmentNumber;
        else static if (is(T == Delivery)) return doc.deliveryNumber;
        else return doc.orderNumber;
    }

    /// Planned date passed and the goods have not arrived. A plain date is due at the end of the day.
    static bool isOverdue(T)(const ref T doc, long nowUnix) {
        if (arrived(doc)) return false;
        immutable due = dueUnix(plannedOf(doc));
        return due != long.min && due < nowUnix;
    }

    static long dueUnix(string planned) pure nothrow {
        immutable t = isoToUnix(planned);
        return t == long.min ? t : (planned.length == 10 ? t + 86_399 : t);
    }

    /// Records the milestone of an event in a process and moves its status. `model` may be TrackingModel.init.
    /// Returns false if nothing changed.
    static bool applyToProcess(ref TrackedProcess p, const ref TrackingModel model, const ref TrackingEvent e) {
        import std.conv : to;

        if (StatusPolicy.isTerminal(p.status)) return false;
        const TrackedProcess before = p;
        immutable latest = !p.lastEventAt.length || isoToUnix(e.eventTimestamp) >= isoToUnix(p.lastEventAt);
        auto defined = splitList(model.milestones);
        auto reached = splitList(p.reachedMilestones);
        string milestone;
        foreach (name; [e.milestone, e.eventType.to!string]) {
            if (!name.length || milestone.length) continue;
            if (!defined.length) milestone = name;
            foreach (d; defined)
                if (normalized(d) == normalized(name)) milestone = d;
        }
        if (milestone.length && !reached.canFind(milestone)) reached ~= milestone;
        p.reachedMilestones = joinList(reached);
        if (!p.startDate.length) p.startDate = e.eventTimestamp;
        if (defined.length) p.completionPercent = share(defined, reached);
        if (latest) {
            p.lastEventAt = e.eventTimestamp;
            if (milestone.length) p.currentMilestone = milestone;
            if (e.eventType == EventType.exception) p.status = ProcessStatus.exception;
            else if (p.status != ProcessStatus.inProgress) p.status = ProcessStatus.inProgress;
        }
        complete(p, defined.length > 0, e.eventTimestamp);
        return p != before;
    }

    /// Completes a running process at 100 %.
    static void complete(ref TrackedProcess p, bool hasGoal, string time) {
        if (hasGoal && p.completionPercent >= 100 && p.status == ProcessStatus.inProgress) {
            p.status = ProcessStatus.completed;
            if (!p.endDate.length) p.endDate = time;
        }
    }

    /// Percentage of the defined milestones that were reached.
    static long share(const string[] defined, const string[] reached) pure {
        if (!defined.length) return 0;
        size_t n;
        foreach (d; defined) if (reached.canFind(d)) n++;
        return cast(long)(100 * n / defined.length);
    }
}

/// Entries of a list field: separated by ',', ';' or a line break; a JSON array of strings is accepted as well.
string[] splitList(string text) pure {
    string[] result;
    string current;
    void add() {
        auto s = current.strip;
        if (s.length && !result.canFind(s)) result ~= s;
        current = null;
    }
    foreach (char c; text) {
        if (c == ',' || c == ';' || c == '\n') add();
        else if (c != '[' && c != ']' && c != '"') current ~= c;
    }
    add();
    return result;
}

string joinList(const string[] items) pure {
    import std.array : join;
    return items.join(",");
}

unittest {
    assert(splitList(" a, b;c\nb") == ["a", "b", "c"]);
    assert(splitList(`["S-1","S-2"]`) == ["S-1", "S-2"]);
    assert(splitList("").length == 0);

    TrackingEvent ev(EventType type, string time, string location = "") {
        TrackingEvent e;
        e.id = "EVT-1";
        e.eventType = type;
        e.eventTimestamp = time;
        e.locationId = location;
        return e;
    }
    Shipment s;
    s.destinationLocationId = "HAM";
    s.plannedArrival = "2026-12-05T12:00:00Z";
    // an intermediate arrival only moves the location
    auto dep = ev(EventType.departure, "2026-12-01T08:00:00Z", "MUC");
    auto stop = ev(EventType.arrival, "2026-12-02T08:00:00Z", "FRA");
    auto fin = ev(EventType.arrival, "2026-12-03T08:00:00Z", "HAM");
    // out of order: the stop is reported before the departure
    assert(TrackingEngine.apply(s, stop) && s.status == ShipmentStatus.created && s.lastLocationId == "FRA");
    assert(TrackingEngine.apply(s, dep) && s.actualDeparture == "2026-12-01T08:00:00Z" && s.lastLocationId == "FRA");
    auto pos = ev(EventType.locationUpdate, "2026-12-02T10:00:00Z");
    TrackingEngine.apply(s, pos);
    assert(s.status == ShipmentStatus.inTransit);
    assert(TrackingEngine.isOverdue(s, isoToUnix("2026-12-06T00:00:00Z")));
    assert(!TrackingEngine.isOverdue(s, isoToUnix("2026-12-04T00:00:00Z")));
    TrackingEngine.apply(s, fin);
    assert(s.status == ShipmentStatus.delivered && s.actualArrival == "2026-12-03T08:00:00Z");
    assert(!TrackingEngine.isOverdue(s, isoToUnix("2026-12-06T00:00:00Z")));

    // an event cannot cancel a document
    auto cancel = ev(EventType.statusChange, "2026-12-04T08:00:00Z");
    cancel.milestone = "cancelled";
    PurchaseOrder po;
    TrackingEngine.apply(po, cancel);
    assert(po.status == PurchaseOrderStatus.created);
    cancel.milestone = "Confirmed";
    TrackingEngine.apply(po, cancel);
    assert(po.status == PurchaseOrderStatus.confirmed);

    // plain dates are due at the end of the day
    po.expectedDeliveryDate = "2026-12-05";
    assert(!TrackingEngine.isOverdue(po, isoToUnix("2026-12-05T20:00:00Z")));
    assert(TrackingEngine.isOverdue(po, isoToUnix("2026-12-06T00:00:00Z")));

    // process progress by milestones
    TrackingModel m;
    m.milestones = "departure, Proof of Delivery";
    TrackedProcess p;
    TrackingEngine.applyToProcess(p, m, dep);
    assert(p.status == ProcessStatus.inProgress && p.completionPercent == 50 && p.currentMilestone == "departure");
    auto pod = ev(EventType.proofOfDelivery, "2026-12-03T09:00:00Z");
    TrackingEngine.applyToProcess(p, m, pod);
    assert(p.status == ProcessStatus.completed && p.completionPercent == 100 && p.endDate == "2026-12-03T09:00:00Z");
    assert(!TrackingEngine.applyToProcess(p, m, dep));      // finished
}
