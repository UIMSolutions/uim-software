/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.application.usecases.tracking_operations;

import std.algorithm : canFind, filter, sort;
import std.array : array;
import std.conv : to;
import std.string : strip;
import std.traits : FieldNameTuple, hasUDA;
import vibe.data.json : Json;
import uim.platform.gtt.application.dtos;
import uim.platform.gtt.application.services;
import uim.platform.gtt.domain;
import uim.platform.gtt.ports;

@safe:

/// Repositories the tracking operations read from and post to.
struct TrackingSources {
    IRepository!Shipment shipments;
    IRepository!Delivery deliveries;
    IRepository!PurchaseOrder purchaseOrders;
    IRepository!SalesOrder salesOrders;
    IRepository!TrackingEvent events;
    IRepository!TrackedProcess processes;
    IRepository!Location locations;
    IRepository!TrackingModel models;

    /// Repository of a tracked document type.
    auto of(T)() {
        static if (is(T == Shipment)) return shipments;
        else static if (is(T == Delivery)) return deliveries;
        else static if (is(T == PurchaseOrder)) return purchaseOrders;
        else static if (is(T == SalesOrder)) return salesOrders;
        else static assert(0, T.stringof ~ " is not a tracked document");
    }
}

/// Object type of a tracked document.
template objectTypeOf(T) {
    static if (is(T == Shipment)) enum objectTypeOf = TrackedObjectType.shipment;
    else static if (is(T == Delivery)) enum objectTypeOf = TrackedObjectType.delivery;
    else static if (is(T == PurchaseOrder)) enum objectTypeOf = TrackedObjectType.purchaseOrder;
    else static if (is(T == SalesOrder)) enum objectTypeOf = TrackedObjectType.salesOrder;
    else enum objectTypeOf = TrackedObjectType.trackedProcess;
}

/// Called for a document that became overdue.
alias OverdueHandler = void delegate(TenantId tenant, string entitySet, string id, string number, string name) @safe;

/// Result of the housekeeping of one tenant.
struct HousekeepingResult {
    size_t overdue;
    size_t purgedEvents;
}

/// Track and trace across the documents:
///
/// * derivations and rules checked before a change is saved: document numbers (unique), normalized times,
///   overdue flag, defaults of an event, documents and progress of a process;
/// * correlation of an event: find the object by key or number, update it, move the processes it belongs to.
///   Events about unknown objects are kept (status error) and matched as soon as the object is created;
/// * follow-ups: a departing shipment takes its deliveries along, arrived deliveries fulfill their orders;
/// * actions: batch ingestion, reprocessing, timeline; housekeeping: overdue documents, event retention.
class TrackingOperationsUseCase {
    private TrackingSources src;
    private IManageEntities!TrackingEvent eventUseCase;
    private IEventPublisher publisher;
    private IClock clock;
    private size_t maxBatch;
    private void delegate(scope void delegate() @safe) @safe unitOfWork;

    this(TrackingSources src, IClock clock, IEventPublisher publisher, size_t maxBatch = 1000) {
        this.src = src;
        this.clock = clock;
        this.publisher = publisher;
        this.maxBatch = maxBatch;
    }

    /// Interactor used to create ingested events with all their rules (composition root).
    void useInteractor(IManageEntities!TrackingEvent events) {
        eventUseCase = events;
    }

    /// Groups the storage changes of one batch (composition root); without it every change is saved at once.
    void useUnitOfWork(void delegate(scope void delegate() @safe) @safe run) {
        unitOfWork = run;
    }

    // --- Derivations and rules --------------------------------------------------------------------------------

    /// Converts all entered times to UTC, so that they can be compared and sorted as text.
    private void normalizeTimes(T)(ref T item) {
        static foreach (name; FieldNameTuple!T) {{
            alias member = __traits(getMember, T, name);
            static if (hasUDA!(member, DateTimeValue) && !hasUDA!(member, System)) {
                immutable t = isoToUnix(__traits(getMember, item, name));
                if (t != long.min) __traits(getMember, item, name) = clock.iso(t);
            }
        }}
    }

    /// Document number (defaults to the key), times and the overdue flag.
    void documentDerivation(T)(const ref Principal actor, const ref T before, ref T item) {
        setNumber(item);
        normalizeTimes(item);
        item.overdue = TrackingEngine.isOverdue(item, clock.nowUnix());
    }

    private static void setNumber(T)(ref T item) {
        static if (is(T == Shipment)) enum field = "shipmentNumber";
        else static if (is(T == Delivery)) enum field = "deliveryNumber";
        else enum field = "orderNumber";
        auto value = __traits(getMember, item, field).strip;
        __traits(getMember, item, field) = value.length ? value : item.id;
    }

    /// Document numbers are unique per tenant and entity set (events are matched by them).
    void documentRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        immutable number = TrackingEngine.numberOf(item);
        if (before.id.length && TrackingEngine.numberOf(before) == number) return;
        foreach (other; src.of!T.findAll(item.tenantId))
            if (other.id != item.id && TrackingEngine.numberOf(other) == number)
                throw new ConflictException("error.duplicateKey", [T.entitySet, number]);
    }

    /// Defaults of a new event: time, name, reporter, position of the location.
    void eventDerivation(const ref Principal actor, const ref TrackingEvent before, ref TrackingEvent e) {
        if (before.id.length) return;
        if (!e.eventTimestamp.length) e.eventTimestamp = clock.nowIso();
        normalizeTimes(e);
        e.trackedObjectId = e.trackedObjectId.strip;
        if (!e.name.length) e.name = e.eventType.to!string;
        if (!e.reportedBy.length) e.reportedBy = actor.username;
        Location place;
        if (!e.latitude.length && !e.longitude.length && src.locations.tryFind(e.tenantId, e.locationId, place)) {
            e.latitude = place.latitude;
            e.longitude = place.longitude;
        }
    }

    /// Clocks of devices may be a little fast, but an event from the far future would block all later ones.
    void eventRule(const ref Principal actor, const ref TrackingEvent before, const ref TrackingEvent e) {
        if (before.id.length) return;
        if (isoToUnix(e.eventTimestamp) > clock.nowUnix() + 86_400)
            throw new ValidationException([FieldError("eventTimestamp", "validation.futureEvent")]);
    }

    void processDerivation(const ref Principal actor, const ref TrackedProcess before, ref TrackedProcess p) {
        normalizeTimes(p);
        p.shipmentIds = joinList(splitList(p.shipmentIds));
        p.deliveryIds = joinList(splitList(p.deliveryIds));
        p.purchaseOrderIds = joinList(splitList(p.purchaseOrderIds));
        p.salesOrderIds = joinList(splitList(p.salesOrderIds));
        p.completionPercent = progressOf(p);
    }

    /// The documents of a process exist in the same tenant (checked for the changed lists).
    void processRule(const ref Principal actor, const ref TrackedProcess before, const ref TrackedProcess p) {
        FieldError[] errors;
        static foreach (T; TrackedDocuments) {{
            enum field = listFieldOf!T;
            immutable ids = __traits(getMember, p, field);
            if (ids != __traits(getMember, before, field))
                foreach (id; splitList(ids))
                    if (!src.of!T.exists(p.tenantId, id))
                        errors ~= FieldError(field, "validation.reference", [T.entitySet, id]);
        }}
        if (errors.length) throw new ValidationException(errors);
    }

    /// Processes keep their documents: a document that belongs to one is not deleted.
    void registerUsages(ReferenceRegistry references) {
        static foreach (T; TrackedDocuments)
            references.registerUsage(T.entitySet, TrackedProcess.entitySet, (TenantId tenant, string id) @safe {
                foreach (p; src.processes.findAll(tenant))
                    if (splitList(__traits(getMember, p, listFieldOf!T)).canFind(id)) return true;
                return false;
            });
    }

    private template listFieldOf(T) {
        static if (is(T == Shipment)) enum listFieldOf = "shipmentIds";
        else static if (is(T == Delivery)) enum listFieldOf = "deliveryIds";
        else static if (is(T == PurchaseOrder)) enum listFieldOf = "purchaseOrderIds";
        else enum listFieldOf = "salesOrderIds";
    }

    /// Progress by the milestones of the model or, without milestones, by the arrived documents.
    private long progressOf(const ref TrackedProcess p) {
        TrackingModel model;
        if (src.models.tryFind(p.tenantId, p.trackingModelId, model)) {
            auto defined = splitList(model.milestones);
            if (defined.length) return TrackingEngine.share(defined, splitList(p.reachedMilestones));
        }
        size_t total, done;
        static foreach (T; TrackedDocuments)
            foreach (id; splitList(__traits(getMember, p, listFieldOf!T))) {
                T doc;
                if (!src.of!T.tryFind(p.tenantId, id, doc)) continue;
                total++;
                if (TrackingEngine.arrived(doc)) done++;
            }
        return total ? cast(long)(100 * done / total) : 0;
    }

    // --- Correlation ------------------------------------------------------------------------------------------

    /// Matches an event with its object and applies it. Returns the event with its new status.
    TrackingEvent correlate(TrackingEvent e) {
        string id, number;
        final switch (e.trackedObjectType) {
        case TrackedObjectType.shipment: applyToDocument!Shipment(e, id, number); break;
        case TrackedObjectType.delivery: applyToDocument!Delivery(e, id, number); break;
        case TrackedObjectType.purchaseOrder: applyToDocument!PurchaseOrder(e, id, number); break;
        case TrackedObjectType.salesOrder: applyToDocument!SalesOrder(e, id, number); break;
        case TrackedObjectType.trackedProcess:
            TrackedProcess p;
            if (src.processes.tryFind(e.tenantId, e.trackedObjectId, p)) {
                id = p.id;
                number = p.id;
            }
            break;
        }
        if (!id.length) {
            e.status = EventStatus.error;
            e.processingNote = "event.unknownObject";
        } else {
            e.trackedObjectId = id;
            e.objectNumber = number;
            e.processingNote = "";
            e.status = applyToProcesses(e) ? EventStatus.correlated : EventStatus.processed;
        }
        src.events.save(e);
        return e;
    }

    private bool resolve(T)(TenantId tenant, string idOrNumber, out T doc) {
        if (src.of!T.tryFind(tenant, idOrNumber, doc)) return true;
        foreach (candidate; src.of!T.findAll(tenant))
            if (TrackingEngine.numberOf(candidate) == idOrNumber) {
                doc = candidate;
                return true;
            }
        return false;
    }

    private void applyToDocument(T)(const ref TrackingEvent e, out string id, out string number) {
        T doc;
        if (!resolve(e.tenantId, e.trackedObjectId, doc)) return;
        id = doc.id;
        number = TrackingEngine.numberOf(doc);
        T after = doc;
        if (TrackingEngine.apply(after, e)) post(src.of!T, doc, after);
    }

    /// Moves every process the object belongs to. Returns false if there is none.
    private bool applyToProcesses(const ref TrackingEvent e) {
        bool found;
        foreach (p; src.processes.findAll(e.tenantId)) {
            if (!belongsTo(p, e.trackedObjectType, e.trackedObjectId)) continue;
            found = true;
            TrackingModel model;
            src.models.tryFind(e.tenantId, p.trackingModelId, model);
            TrackedProcess after = p;
            auto changed = TrackingEngine.applyToProcess(after, model, e);
            if (!splitList(model.milestones).length && !StatusPolicy.isTerminal(after.status)) {
                after.completionPercent = progressOf(after);
                TrackingEngine.complete(after, true, e.eventTimestamp);
                changed = after != p;
            }
            if (changed) post(src.processes, p, after);
        }
        return found;
    }

    private static bool belongsTo(const ref TrackedProcess p, TrackedObjectType type, string id) {
        final switch (type) {
        case TrackedObjectType.shipment: return splitList(p.shipmentIds).canFind(id);
        case TrackedObjectType.delivery: return splitList(p.deliveryIds).canFind(id);
        case TrackedObjectType.purchaseOrder: return splitList(p.purchaseOrderIds).canFind(id);
        case TrackedObjectType.salesOrder: return splitList(p.salesOrderIds).canFind(id);
        case TrackedObjectType.trackedProcess: return p.id == id;
        }
    }

    /// Saves a system posting and publishes it like a change made by a user.
    private void post(T)(IRepository!T repo, const ref T before, ref T after) {
        after.modifiedBy = systemActor;
        after.modifiedAt = clock.nowIso();
        static if (__traits(hasMember, T, "overdue"))
            after.overdue = TrackingEngine.isOverdue(after, clock.nowUnix());
        repo.save(after);
        publisher.publish(DomainEvent(T.entitySet ~ ".updated", after.tenantId, after.id, systemActor, after.modifiedAt,
            toJson(after), before.status.to!string, toJson(before)));
    }

    // --- Follow-ups of a change (domain events) ----------------------------------------------------------------

    /// A new document: events that arrived before it are matched now, in the order they happened.
    void documentCreated(T)(const ref T doc) {
        auto waiting = src.events.findAll(doc.tenantId).filter!((ref e) => e.status == EventStatus.error
            && e.trackedObjectType == objectTypeOf!T
            && (e.trackedObjectId == doc.id || e.trackedObjectId == numberOrKey(doc))).array;
        waiting.sort!((a, b) => a.eventTimestamp < b.eventTimestamp);
        foreach (e; waiting) correlate(e);
    }

    /// A new process, or one with more documents: the events its documents already have count as well.
    void processLinked(const ref TrackedProcess p) {
        TrackedProcess after = p;
        TrackingModel model;
        src.models.tryFind(p.tenantId, p.trackingModelId, model);
        auto events = src.events.findAll(p.tenantId).filter!((ref e) => e.status != EventStatus.error
            && belongsTo(p, e.trackedObjectType, e.trackedObjectId)).array;
        events.sort!((a, b) => a.eventTimestamp < b.eventTimestamp);
        foreach (ref e; events) TrackingEngine.applyToProcess(after, model, e);
        if (!StatusPolicy.isTerminal(after.status)) after.completionPercent = progressOf(after);
        if (after != p) post(src.processes, p, after);
    }

    private static string numberOrKey(T)(const ref T doc) {
        static if (is(T == TrackedProcess)) return doc.id;
        else return TrackingEngine.numberOf(doc);
    }

    /// A shipment on its way takes its deliveries along.
    void shipmentDeparted(const ref Shipment s) {
        foreach (d; src.deliveries.findAll(s.tenantId))
            if (d.shipmentId == s.id && (d.status == DeliveryStatus.created || d.status == DeliveryStatus.dispatched))
                advance(d, DeliveryStatus.inTransit);
    }

    /// Orders follow their deliveries: shipped with the first one, fulfilled with the last one.
    void deliveryChanged(const ref Delivery d) {
        PurchaseOrder po;
        if (src.purchaseOrders.tryFind(d.tenantId, d.purchaseOrderId, po))
            followDeliveries!"purchaseOrderId"(po, d, PurchaseOrderStatus.shipped, PurchaseOrderStatus.received);
        SalesOrder so;
        if (src.salesOrders.tryFind(d.tenantId, d.salesOrderId, so))
            followDeliveries!"salesOrderId"(so, d, SalesOrderStatus.shipped, SalesOrderStatus.delivered);
    }

    private void followDeliveries(string field, T, S)(ref T order, const ref Delivery changed, S onTheWay, S fulfilled) {
        size_t total, arrived, moving;
        foreach (d; src.deliveries.findAll(order.tenantId)) {
            if (__traits(getMember, d, field) != order.id || d.status == DeliveryStatus.cancelled) continue;
            total++;
            if (d.status == DeliveryStatus.received || d.status == DeliveryStatus.confirmed) arrived++;
            else if (d.status == DeliveryStatus.dispatched || d.status == DeliveryStatus.inTransit) moving++;
        }
        // An order that arrived is not moved back, and an exception is resolved by the users.
        if (TrackingEngine.arrived(order) || order.status == S.exception) return;
        if (total && arrived == total) {
            T after = order;
            if (!after.actualDeliveryDate.length) after.actualDeliveryDate = changed.actualDate;
            after.status = fulfilled;
            post(src.of!T, order, after);
        } else if (arrived + moving > 0 && order.status != onTheWay)
            advance(order, onTheWay);
    }

    private void advance(T, S)(const ref T doc, S status) {
        if (!StatusPolicy.allowed(doc.status, status)) return;
        T after = doc;
        after.status = status;
        post(src.of!T, doc, after);
    }

    /// The status of a document changed: processes measured by their documents make progress.
    void documentMoved(TenantId tenant, TrackedObjectType type, string id) {
        foreach (p; src.processes.findAll(tenant)) {
            if (StatusPolicy.isTerminal(p.status) || !belongsTo(p, type, id)) continue;
            TrackedProcess after = p;
            after.completionPercent = progressOf(p);
            if (after.completionPercent > 0 && after.status == ProcessStatus.initiated) {
                after.status = ProcessStatus.inProgress;
                if (!after.startDate.length) after.startDate = clock.nowIso();
            }
            TrackingEngine.complete(after, true, clock.nowIso());
            if (after != p) post(src.processes, p, after);
        }
    }

    // --- Actions ----------------------------------------------------------------------------------------------

    /// Ingests a batch of events (POST /api/v1/gtt/ingest): a JSON array, {"events": [...]} or one event.
    /// Invalid events are reported per index; the valid ones are accepted.
    Json ingest(const ref Principal actor, Json payload) {
        Json result;
        void work() @safe { result = ingestAll(actor, payload); }
        if (unitOfWork !is null) unitOfWork(&work);
        else work();
        return result;
    }

    private Json ingestAll(const ref Principal actor, Json payload) @trusted {
        requireScope(actor, Scope.Report);
        Json[] records;
        if (payload.type == Json.Type.array)
            foreach (r; payload.byValue) records ~= r;
        else if (payload.type == Json.Type.object && "events" in payload && payload["events"].type == Json.Type.array)
            foreach (r; payload["events"].byValue) records ~= r;
        else if (payload.type == Json.Type.object && payload.length)
            records ~= payload;
        if (!records.length)
            throw new ValidationException([FieldError("events", "validation.required")]);
        if (records.length > maxBatch)
            throw new ValidationException([FieldError("events", "validation.batchSize", [maxBatch.to!string])]);

        auto accepted = Json.emptyArray, errors = Json.emptyArray;
        long unmatched;
        foreach (i, record; records) {
            try {
                auto created = eventUseCase.create(actor, record);
                TrackingEvent e;
                if (!src.events.tryFind(actor.tenantId, created.id, e)) e = created;   // status after the correlation
                auto j = Json.emptyObject;
                j["id"] = e.id;
                j["status"] = e.status.to!string;
                j["trackedObjectId"] = e.trackedObjectId;
                accepted ~= j;
                if (e.status == EventStatus.error) unmatched++;
            } catch (GttException ex) {
                auto j = Json.emptyObject;
                j["index"] = cast(long) i;
                j["messageKey"] = ex.messageKey;
                auto details = Json.emptyArray;
                foreach (f; ex.fieldErrors)
                    details ~= Json(["field": Json(f.field), "messageKey": Json(f.messageKey)]);
                j["details"] = details;
                errors ~= j;
            }
        }
        auto j = Json.emptyObject;
        j["received"] = cast(long) records.length;
        j["accepted"] = cast(long) accepted.length;
        j["rejected"] = cast(long) errors.length;
        j["unmatched"] = unmatched;
        j["events"] = accepted;
        j["errors"] = errors;
        return j;
    }

    /// Tries to match an event again (after its object was created or its number was corrected).
    TrackingEvent reprocess(const ref Principal actor, string id) {
        requireScope(actor, Scope.Edit);
        TrackingEvent e;
        if (!src.events.tryFind(actor.tenantId, id, e))
            throw new NotFoundException(TrackingEvent.entitySet, id);
        return e.status == EventStatus.error || e.status == EventStatus.created ? correlate(e) : e;
    }

    /// Timeline of a document or process, latest entry first, and the expected events of its tracking model:
    /// { eventCount, entries: [{time, eventType, title, milestone, locationId, location, actor, id, objectNumber}],
    ///   expected: [{eventType, reached, time}] }.
    Json timeline(T)(const ref Principal actor, string id) if (is(typeof(objectTypeOf!T)) && isEntity!T) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        T object;
        static if (is(T == TrackedProcess)) auto repo = src.processes;
        else auto repo = src.of!T;
        if (!repo.tryFind(tenant, id, object))
            throw new NotFoundException(T.entitySet, id);

        auto events = src.events.findAll(tenant).filter!((ref e) {
            if (e.status == EventStatus.error) return false;
            if (e.trackedObjectType == objectTypeOf!T && e.trackedObjectId == id) return true;
            static if (is(T == TrackedProcess)) return belongsTo(object, e.trackedObjectType, e.trackedObjectId);
            else return false;
        }).array;
        events.sort!((a, b) => a.eventTimestamp != b.eventTimestamp ? a.eventTimestamp > b.eventTimestamp : a.id > b.id);

        string[string] places;
        foreach (l; src.locations.findAll(tenant)) places[l.id] = l.name;
        auto entries = Json.emptyArray;
        foreach (ref e; events) {
            auto j = Json.emptyObject;
            j["time"] = e.eventTimestamp;
            j["eventType"] = e.eventType.to!string;
            j["title"] = e.name;
            j["milestone"] = e.milestone;
            j["locationId"] = e.locationId;
            j["location"] = places.get(e.locationId, e.locationId);
            j["actor"] = e.reportedBy;
            j["id"] = e.id;
            j["objectType"] = e.trackedObjectType.to!string;
            j["objectNumber"] = e.objectNumber;
            entries ~= j;
        }

        auto expected = Json.emptyArray;
        static if (__traits(hasMember, T, "trackingModelId")) {
            TrackingModel model;
            if (src.models.tryFind(tenant, object.trackingModelId, model))
                foreach (name; splitList(model.expectedEvents)) {
                    EventType type;
                    if (!tryEnum(name, type)) continue;
                    string first;
                    foreach_reverse (ref e; events)
                        if (e.eventType == type) { first = e.eventTimestamp; break; }
                    expected ~= Json(["eventType": Json(type.to!string), "reached": Json(first.length > 0), "time": Json(first)]);
                }
        }
        auto j = Json.emptyObject;
        j["entitySet"] = T.entitySet;
        j["id"] = id;
        j["eventCount"] = cast(long) entries.length;
        j["entries"] = entries;
        j["expected"] = expected;
        return j;
    }

    // --- Housekeeping -----------------------------------------------------------------------------------------

    /// Flags documents that became overdue (shipments on their way become delayed) and purges events of
    /// finished objects after the retention period.
    HousekeepingResult housekeeping(TenantId tenant, long retentionDays, OverdueHandler onOverdue) {
        HousekeepingResult result;
        immutable now = clock.nowUnix();
        static foreach (T; TrackedDocuments)
            foreach (doc; src.of!T.findAll(tenant)) {
                if (doc.overdue || !TrackingEngine.isOverdue(doc, now)) continue;
                T after = doc;
                static if (is(T == Shipment))
                    if (doc.status == ShipmentStatus.inTransit) after.status = ShipmentStatus.delayed;
                post(src.of!T, doc, after);
                result.overdue++;
                if (onOverdue !is null)
                    onOverdue(tenant, T.entitySet, doc.id, TrackingEngine.numberOf(doc), doc.name);
            }
        immutable limit = clock.iso(now - retentionDays * 86_400);
        foreach (e; src.events.findAll(tenant))
            if (e.createdAt < limit && !stillTracked(e) && src.events.remove(tenant, e.id))
                result.purgedEvents++;
        return result;
    }

    private bool stillTracked(const ref TrackingEvent e) {
        bool open(T)(IRepository!T repo) {
            T doc;
            return repo.tryFind(e.tenantId, e.trackedObjectId, doc) && !StatusPolicy.isTerminal(doc.status);
        }
        final switch (e.trackedObjectType) {
        case TrackedObjectType.shipment: return open(src.shipments);
        case TrackedObjectType.delivery: return open(src.deliveries);
        case TrackedObjectType.purchaseOrder: return open(src.purchaseOrders);
        case TrackedObjectType.salesOrder: return open(src.salesOrders);
        case TrackedObjectType.trackedProcess: return open(src.processes);
        }
    }
}
