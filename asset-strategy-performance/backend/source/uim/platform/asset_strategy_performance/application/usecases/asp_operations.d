/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.asp_operations;

import std.algorithm : canFind, count, filter, map, sort;
import std.array : array;
import std.conv : to;
import std.string : strip;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.dtos;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// Repositories the asset strategy operations read from and post to.
struct AspSources {
    IRepository!Location locations;
    IRepository!Model models;
    IRepository!Equipment equipment;
    IRepository!Function functions;
    IRepository!FailureMode failureModes;
    IRepository!Assessment assessments;
    IRepository!Instruction instructions;
    IRepository!Indicator indicators;

    /// Repository of an entity.
    auto of(T)() {
        static if (is(T == Location)) return locations;
        else static if (is(T == Model)) return models;
        else static if (is(T == Equipment)) return equipment;
        else static if (is(T == Function)) return functions;
        else static if (is(T == FailureMode)) return failureModes;
        else static if (is(T == Assessment)) return assessments;
        else static if (is(T == Instruction)) return instructions;
        else static if (is(T == Indicator)) return indicators;
        else static assert(0, T.stringof ~ " is not a business entity");
    }
}

/// Number field of a numbered object.
template numberFieldOf(T) {
    static if (is(T == Location)) enum numberFieldOf = "locationNumber";
    else static if (is(T == Model)) enum numberFieldOf = "modelNumber";
    else static if (is(T == Equipment)) enum numberFieldOf = "equipmentNumber";
    else static if (is(T == Instruction)) enum numberFieldOf = "instructionNumber";
    else enum numberFieldOf = "id";
}

/// Number of an object (its key if it has none).
string numberOf(T)(const ref T item) {
    return __traits(getMember, item, numberFieldOf!T);
}

/// Called for an object that became overdue (mitigation, review or maintenance).
alias OverdueHandler = void delegate(TenantId tenant, string entitySet, string id, string number, string name,
    string assignee) @safe;

/// Result of the housekeeping of one tenant.
struct HousekeepingResult {
    size_t overdue;
    size_t purged;
}

/// Asset strategy and performance management across the objects:
///
/// * derivations and rules checked before a change is saved: unique numbers and serial numbers, location hierarchy
///   without cycles, the maintenance schedule, FMEA risk priority, assessment score and criticality, indicator status;
/// * roll-ups maintained by the system: criticality and risk score of the equipment from its approved assessment,
///   open failure modes and highest RPN, condition from the indicators, equipment counts of locations and models;
/// * queries: risk profile of a piece of equipment, equipment below a location, the risk matrix;
/// * housekeeping: overdue mitigations, reviews and maintenance, retention of archived assessments.
class AspOperationsUseCase {
    private AspSources src;
    private IClock clock;
    private IEventPublisher publisher;

    this(AspSources src, IClock clock, IEventPublisher publisher) {
        this.src = src;
        this.clock = clock;
        this.publisher = publisher;
    }

    // --- Derivations and rules --------------------------------------------------------------------------------

    /// The number defaults to the key.
    void numberDerivation(T)(const ref Principal actor, const ref T before, ref T item) {
        enum field = numberFieldOf!T;
        auto value = __traits(getMember, item, field).strip;
        __traits(getMember, item, field) = value.length ? value : item.id;
    }

    /// Numbers are unique per tenant and entity set.
    void numberRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        immutable number = numberOf(item);
        if (before.id.length && numberOf(before) == number) return;
        foreach (other; src.of!T.findAll(item.tenantId))
            if (other.id != item.id && numberOf(other) == number)
                throw new ConflictException("error.duplicateKey", [T.entitySet, number]);
    }

    /// Objects cannot be added to decommissioned equipment.
    void equipmentAliveRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        if (!item.equipmentId.length || item.equipmentId == before.equipmentId) return;
        Equipment e;
        if (src.equipment.tryFind(item.tenantId, item.equipmentId, e) && e.status == EquipmentStatus.decommissioned)
            throw new ValidationException([FieldError("equipmentId", "validation.equipmentDecommissioned", [numberOf(e)])]);
    }

    /// Depth of a location below the root of its hierarchy.
    void locationDerivation(const ref Principal actor, const ref Location before, ref Location l) {
        long level;
        bool[string] seen;
        auto parent = l.parentLocationId;
        while (parent.length && parent !in seen && level < 100) {
            seen[parent] = true;
            Location p;
            if (!src.locations.tryFind(l.tenantId, parent, p)) break;
            level++;
            parent = p.parentLocationId;
        }
        l.level = level;
    }

    /// A location is never its own ancestor; equipment cannot remain at a decommissioned location.
    void locationRule(const ref Principal actor, const ref Location before, const ref Location l) {
        if (l.parentLocationId.length && l.parentLocationId != before.parentLocationId) {
            bool[string] seen;
            string current = l.parentLocationId;
            while (current.length && current !in seen) {
                if (current == l.id)
                    throw new ValidationException([FieldError("parentLocationId", "validation.cycle")]);
                seen[current] = true;
                Location p;
                if (!src.locations.tryFind(l.tenantId, current, p)) break;
                current = p.parentLocationId;
            }
        }
        if (l.status == LocationStatus.decommissioned && before.status != LocationStatus.decommissioned) {
            foreach (e; src.equipment.findAll(l.tenantId))
                if (e.locationId == l.id && AspEngine.inService(e.status))
                    throw new ConflictException("error.stillInstalled", [numberOf(l), numberOf(e)]);
        }
    }

    /// Manufacturer from the model, next maintenance date from the last one and the interval, overdue flag.
    void equipmentDerivation(const ref Principal actor, const ref Equipment before, ref Equipment e) {
        if (!e.manufacturer.strip.length && e.modelId.length) {
            Model m;
            if (src.models.tryFind(e.tenantId, e.modelId, m)) e.manufacturer = m.manufacturer;
        }
        immutable scheduleChanged = e.lastMaintenanceDate != before.lastMaintenanceDate
            || e.maintenanceIntervalDays != before.maintenanceIntervalDays;
        if (e.maintenanceIntervalDays > 0 && (scheduleChanged || !e.nextMaintenanceDate.length)
                && e.nextMaintenanceDate == before.nextMaintenanceDate) {
            immutable next = AspEngine.nextMaintenance(e.lastMaintenanceDate, e.maintenanceIntervalDays);
            if (next.length) e.nextMaintenanceDate = next;
        }
        e.maintenanceOverdue = AspEngine.isMaintenanceOverdue(e, clock.nowUnix());
    }

    /// Serial numbers are unique per tenant; new assignments need a model that is not obsolete and a location in
    /// operation.
    void equipmentRule(const ref Principal actor, const ref Equipment before, const ref Equipment e) {
        FieldError[] errors;
        immutable serial = e.serialNumber.strip;
        if (serial.length && serial != before.serialNumber.strip)
            foreach (other; src.equipment.findAll(e.tenantId))
                if (other.id != e.id && other.serialNumber.strip == serial)
                    throw new ConflictException("error.duplicateSerial", [serial, numberOf(other)]);
        if (e.modelId.length && e.modelId != before.modelId) {
            Model m;
            if (src.models.tryFind(e.tenantId, e.modelId, m) && m.status == ModelStatus.obsolete)
                errors ~= FieldError("modelId", "validation.modelObsolete", [numberOf(m)]);
        }
        if (e.locationId.length && e.locationId != before.locationId) {
            Location l;
            if (src.locations.tryFind(e.tenantId, e.locationId, l) && l.status == LocationStatus.decommissioned)
                errors ~= FieldError("locationId", "validation.locationDecommissioned", [numberOf(l)]);
        }
        if (errors.length) throw new ValidationException(errors);
    }

    /// Risk priority number, risk level and overdue flag of a failure mode; the model from the equipment.
    void failureModeDerivation(const ref Principal actor, const ref FailureMode before, ref FailureMode f) {
        f.riskPriorityNumber = AspEngine.riskPriorityNumber(f.severity, f.occurrence, f.detection);
        f.riskLevel = AspEngine.failureRisk(f.riskPriorityNumber, f.severity);
        f.overdue = AspEngine.isOverdue(f, clock.nowUnix());
        if (!f.modelId.length && f.equipmentId.length) {
            Equipment e;
            if (src.equipment.tryFind(f.tenantId, f.equipmentId, e)) f.modelId = e.modelId;
        }
    }

    /// The failing function belongs to the same equipment; a planned mitigation is described.
    void failureModeRule(const ref Principal actor, const ref FailureMode before, const ref FailureMode f) {
        FieldError[] errors;
        if (f.functionId.length && (f.functionId != before.functionId || f.equipmentId != before.equipmentId)) {
            Function fn;
            if (src.functions.tryFind(f.tenantId, f.functionId, fn) && fn.equipmentId != f.equipmentId)
                errors ~= FieldError("functionId", "validation.functionEquipment", [fn.name]);
        }
        if (f.status == FailureModeStatus.mitigationPlanned && before.status != FailureModeStatus.mitigationPlanned
                && !f.mitigation.strip.length)
            errors ~= FieldError("mitigation", "validation.required");
        if (errors.length) throw new ValidationException(errors);
    }

    /// Consequence, score, risk level and criticality of an assessment; assessor and date default to the user / today.
    void assessmentDerivation(const ref Principal actor, const ref Assessment before, ref Assessment a) {
        a.consequence = AspEngine.consequenceOf(a);
        a.score = a.likelihood * a.consequence;
        a.riskLevel = AspEngine.matrixRisk(a.score);
        a.criticality = AspEngine.criticalityOf(a.score, a.safetyImpact, a.environmentalImpact);
        if (!a.assessedBy.strip.length) a.assessedBy = actor.displayName.length ? actor.displayName : actor.username;
        if (!a.assessmentDate.length) a.assessmentDate = clock.nowIso()[0 .. 10];
        a.overdue = AspEngine.isReviewOverdue(a, clock.nowUnix());
    }

    /// An assessment is completed with findings and approved with a review date.
    void assessmentRule(const ref Principal actor, const ref Assessment before, const ref Assessment a) {
        FieldError[] errors;
        if (a.status == AssessmentStatus.completed && before.status != AssessmentStatus.completed && !a.findings.strip.length)
            errors ~= FieldError("findings", "validation.required");
        if (a.status == AssessmentStatus.approved && before.status != AssessmentStatus.approved && !a.nextReviewDate.length)
            errors ~= FieldError("nextReviewDate", "validation.required");
        if (errors.length) throw new ValidationException(errors);
    }

    void instructionDerivation(const ref Principal actor, const ref Instruction before, ref Instruction i) {
        i.stepCount = cast(long) AspEngine.steps(i.steps).length;
    }

    /// A released instruction has steps; the mitigated failure mode belongs to the same equipment.
    void instructionRule(const ref Principal actor, const ref Instruction before, const ref Instruction i) {
        FieldError[] errors;
        if (i.status == ReleaseStatus.released && before.status != ReleaseStatus.released && i.stepCount == 0)
            errors ~= FieldError("steps", "validation.noSteps");
        if (i.failureModeId.length && i.equipmentId.length
                && (i.failureModeId != before.failureModeId || i.equipmentId != before.equipmentId)) {
            FailureMode f;
            if (src.failureModes.tryFind(i.tenantId, i.failureModeId, f) && f.equipmentId.length && f.equipmentId != i.equipmentId)
                errors ~= FieldError("failureModeId", "validation.failureModeEquipment", [f.name]);
        }
        if (errors.length) throw new ValidationException(errors);
    }

    /// A new reading (value or time) keeps the previous value, stamps the time when none was given, and gives the
    /// status; entering warning or critical counts as a breach.
    void indicatorDerivation(const ref Principal actor, const ref Indicator before, ref Indicator i) {
        immutable valueChanged = i.currentValue != before.currentValue;
        if (valueChanged && i.measuredAt == before.measuredAt)
            i.measuredAt = clock.nowIso();
        if (before.id.length && (valueChanged || i.measuredAt != before.measuredAt))
            i.previousValue = before.currentValue;
        i.status = AspEngine.indicatorStatus(i);
        if (i.status >= IndicatorStatus.warning && i.status > before.status)
            i.breaches = before.breaches + 1;
    }

    // --- Roll-ups (domain events) ------------------------------------------------------------------------------

    /// Recomputes the values of a piece of equipment that come from its other objects: criticality and risk score
    /// from the latest approved assessment, open failure modes and their highest RPN, condition from the indicators.
    void refreshEquipment(TenantId tenant, string equipmentId) {
        Equipment e;
        if (!equipmentId.length || !src.equipment.tryFind(tenant, equipmentId, e)) return;
        if (StatusPolicy.isTerminal(e.status)) return;              // sealed
        Equipment after = e;
        deriveRollups(after);
        if (after == e) return;
        post(src.equipment, e, after);
    }

    private void deriveRollups(ref Equipment e) {
        Assessment latest;
        bool found;
        foreach (a; src.assessments.findAll(e.tenantId))
            if (a.equipmentId == e.id && a.status == AssessmentStatus.approved && (!found || a.approvedAt > latest.approvedAt)) {
                latest = a;
                found = true;
            }
        e.criticality = found ? latest.criticality : Criticality.unassessed;
        e.riskScore = found ? latest.score : 0;

        long open, highest;
        foreach (f; src.failureModes.findAll(e.tenantId))
            if (f.equipmentId == e.id && AspEngine.isOpen(f.status)) {
                open++;
                if (f.riskPriorityNumber > highest) highest = f.riskPriorityNumber;
            }
        e.openFailureModes = open;
        e.highestRpn = highest;

        IndicatorStatus[] states;
        foreach (i; src.indicators.findAll(e.tenantId))
            if (i.equipmentId == e.id) states ~= i.status;
        e.conditionStatus = AspEngine.worst(states);
        e.maintenanceOverdue = AspEngine.isMaintenanceOverdue(e, clock.nowUnix());
    }

    /// Equipment counters of a location and of a model.
    void recountLocation(TenantId tenant, string locationId) {
        Location l;
        if (!locationId.length || !src.locations.tryFind(tenant, locationId, l) || StatusPolicy.isTerminal(l.status)) return;
        immutable n = cast(long) src.equipment.findAll(tenant)
            .count!((ref e) => e.locationId == locationId && AspEngine.inService(e.status));
        if (n == l.equipmentCount) return;
        Location after = l;
        after.equipmentCount = n;
        post(src.locations, l, after);
    }

    void recountModel(TenantId tenant, string modelId) {
        Model m;
        if (!modelId.length || !src.models.tryFind(tenant, modelId, m) || StatusPolicy.isTerminal(m.status)) return;
        immutable n = cast(long) src.equipment.findAll(tenant)
            .count!((ref e) => e.modelId == modelId && AspEngine.inService(e.status));
        if (n == m.equipmentCount) return;
        Model after = m;
        after.equipmentCount = n;
        post(src.models, m, after);
    }

    /// An approved assessment replaces the previously approved one of the same type (archived as a system posting).
    /// Returns the number of archived assessments.
    size_t assessmentApproved(const ref Assessment a) {
        size_t n;
        foreach (other; src.assessments.findAll(a.tenantId)) {
            if (other.id == a.id || other.equipmentId != a.equipmentId || other.assessmentType != a.assessmentType
                    || other.status != AssessmentStatus.approved)
                continue;
            Assessment after = other;
            after.status = AssessmentStatus.archived;
            after.overdue = false;
            post(src.assessments, other, after, a.approvedBy);
            n++;
        }
        refreshEquipment(a.tenantId, a.equipmentId);
        return n;
    }

    /// Saves a system posting with its lifecycle stamps and publishes it like a change made by a user.
    private void post(T)(IRepository!T repo, const ref T before, ref T after, string actorName = systemActor) {
        Principal actor;
        actor.username = actorName.length ? actorName : systemActor;
        after.modifiedBy = systemActor;
        after.modifiedAt = clock.nowIso();
        applyLifecycleStamps(after, before, actor, after.modifiedAt);
        repo.save(after);
        static if (__traits(hasMember, T, "status"))
            immutable previousStatus = before.status.to!string;
        else
            immutable previousStatus = "";
        publisher.publish(DomainEvent(T.entitySet ~ ".updated", after.tenantId, after.id, systemActor, after.modifiedAt,
            toJson(after), previousStatus, toJson(before)));
    }

    // --- Queries ----------------------------------------------------------------------------------------------

    /// Risk profile of a piece of equipment: { equipmentId, equipmentNumber, name, criticality, riskScore,
    /// conditionStatus, highestRpn, openFailureModes, functions, failureModes: [...by RPN], indicators: [...],
    /// assessments: [...latest first], instructions: [...] }.
    Json riskProfile(const ref Principal actor, string equipmentId) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        Equipment e;
        if (!src.equipment.tryFind(tenant, equipmentId, e))
            throw new NotFoundException(Equipment.entitySet, equipmentId);

        auto modes = src.failureModes.findAll(tenant).filter!((ref f) => f.equipmentId == e.id).array;
        modes.sort!((a, b) => a.riskPriorityNumber != b.riskPriorityNumber ? a.riskPriorityNumber > b.riskPriorityNumber : a.id < b.id);
        auto failureModes = Json.emptyArray;
        foreach (ref f; modes)
            failureModes ~= Json(["entitySet": Json(FailureMode.entitySet), "id": Json(f.id), "name": Json(f.name),
                "riskPriorityNumber": Json(f.riskPriorityNumber), "riskLevel": Json(f.riskLevel.to!string),
                "severity": Json(f.severity), "status": Json(f.status.to!string), "overdue": Json(f.overdue),
                "open": Json(AspEngine.isOpen(f.status))]);

        auto indicators = Json.emptyArray;
        foreach (i; src.indicators.findAll(tenant))
            if (i.equipmentId == e.id)
                indicators ~= Json(["entitySet": Json(Indicator.entitySet), "id": Json(i.id), "name": Json(i.name),
                    "indicatorType": Json(i.indicatorType.to!string), "currentValue": Json(i.currentValue),
                    "previousValue": Json(i.previousValue), "unit": Json(i.unit), "thresholdWarning": Json(i.thresholdWarning),
                    "thresholdCritical": Json(i.thresholdCritical), "measuredAt": Json(i.measuredAt), "status": Json(i.status.to!string)]);

        auto asm_ = src.assessments.findAll(tenant).filter!((ref a) => a.equipmentId == e.id).array;
        asm_.sort!((a, b) => a.assessmentDate != b.assessmentDate ? a.assessmentDate > b.assessmentDate : a.id > b.id);
        auto assessments = Json.emptyArray;
        foreach (ref a; asm_)
            assessments ~= Json(["entitySet": Json(Assessment.entitySet), "id": Json(a.id), "name": Json(a.name),
                "assessmentType": Json(a.assessmentType.to!string), "likelihood": Json(a.likelihood),
                "consequence": Json(a.consequence), "score": Json(a.score), "riskLevel": Json(a.riskLevel.to!string),
                "criticality": Json(a.criticality.to!string), "assessmentDate": Json(a.assessmentDate),
                "status": Json(a.status.to!string)]);

        auto instructions = Json.emptyArray;
        foreach (i; src.instructions.findAll(tenant))
            if (i.equipmentId == e.id || (e.modelId.length && i.modelId == e.modelId && !i.equipmentId.length))
                instructions ~= Json(["entitySet": Json(Instruction.entitySet), "id": Json(i.id),
                    "number": Json(i.instructionNumber), "name": Json(i.name), "instructionType": Json(i.instructionType.to!string),
                    "intervalDays": Json(i.intervalDays), "revision": Json(i.revision), "status": Json(i.status.to!string)]);

        auto j = Json.emptyObject;
        j["equipmentId"] = e.id;
        j["equipmentNumber"] = e.equipmentNumber;
        j["name"] = e.name;
        j["criticality"] = e.criticality.to!string;
        j["riskScore"] = e.riskScore;
        j["conditionStatus"] = e.conditionStatus.to!string;
        j["highestRpn"] = e.highestRpn;
        j["openFailureModes"] = e.openFailureModes;
        j["functions"] = cast(long) src.functions.findAll(tenant).count!((ref f) => f.equipmentId == e.id);
        j["failureModes"] = failureModes;
        j["indicators"] = indicators;
        j["assessments"] = assessments;
        j["instructions"] = instructions;
        return j;
    }

    /// Equipment installed at a location and below it: { locationId, count, entries: [{id, equipmentNumber, name,
    /// locationId, locationName, depth, criticality, conditionStatus, status}] } ordered by the hierarchy.
    Json locationEquipment(const ref Principal actor, string locationId) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        Location root;
        if (!src.locations.tryFind(tenant, locationId, root))
            throw new NotFoundException(Location.entitySet, locationId);
        Location[][string] children;
        foreach (l; src.locations.findAll(tenant)) children[l.parentLocationId] ~= l;
        Equipment[][string] installed;
        foreach (e; src.equipment.findAll(tenant)) installed[e.locationId] ~= e;

        auto entries = Json.emptyArray;
        bool[string] visited;
        void walk(const ref Location l, long depth) @safe {
            if (l.id in visited || depth > 50) return;
            visited[l.id] = true;
            auto here = installed.get(l.id, null);
            here.sort!((a, b) => a.equipmentNumber < b.equipmentNumber);
            foreach (ref e; here)
                entries ~= Json(["entitySet": Json(Equipment.entitySet), "id": Json(e.id), "equipmentNumber": Json(e.equipmentNumber),
                    "name": Json(e.name), "locationId": Json(l.id), "locationName": Json(l.name), "depth": Json(depth),
                    "criticality": Json(e.criticality.to!string), "conditionStatus": Json(e.conditionStatus.to!string),
                    "status": Json(e.status.to!string)]);
            auto subs = children.get(l.id, null);
            subs.sort!((a, b) => a.locationNumber < b.locationNumber);
            foreach (ref s; subs) walk(s, depth + 1);
        }
        walk(root, 0);
        auto j = Json.emptyObject;
        j["locationId"] = root.id;
        j["count"] = cast(long) entries.length;
        j["entries"] = entries;
        return j;
    }

    /// 5 × 5 risk matrix of the equipment in service by their approved assessment:
    /// { total, unassessed, cells: [{likelihood, consequence, score, riskLevel, count, equipmentIds}] }.
    Json riskMatrix(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        bool[string] inService;
        foreach (e; src.equipment.findAll(tenant))
            if (AspEngine.inService(e.status)) inService[e.id] = true;
        Assessment[string] current;
        foreach (a; src.assessments.findAll(tenant))
            if (a.status == AssessmentStatus.approved && a.equipmentId in inService) {
                if (auto p = a.equipmentId in current) {
                    if (a.approvedAt > p.approvedAt) *p = a;
                } else {
                    current[a.equipmentId] = a;
                }
            }

        string[][25] ids;
        foreach (a; current.byValue) {
            immutable l = a.likelihood < 1 ? 1 : (a.likelihood > 5 ? 5 : a.likelihood);
            immutable c = a.consequence < 1 ? 1 : (a.consequence > 5 ? 5 : a.consequence);
            ids[(l - 1) * 5 + (c - 1)] ~= a.equipmentId;
        }
        auto cells = Json.emptyArray;
        foreach (l; 1 .. 6)
            foreach (c; 1 .. 6) {
                auto list = ids[(l - 1) * 5 + (c - 1)];
                list.sort();
                auto arr = Json.emptyArray;
                foreach (id; list) arr ~= Json(id);
                cells ~= Json(["likelihood": Json(l), "consequence": Json(c), "score": Json(l * c),
                    "riskLevel": Json(AspEngine.matrixRisk(l * c).to!string), "count": Json(cast(long) list.length),
                    "equipmentIds": arr]);
            }
        auto j = Json.emptyObject;
        j["total"] = cast(long) inService.length;
        j["unassessed"] = cast(long) (inService.length - current.length);
        j["cells"] = cells;
        return j;
    }

    /// Recomputes the derived values of all objects of a tenant (after an import or a migration). No events are
    /// published. Returns the number of updated objects.
    size_t recalculate(TenantId tenant) {
        Principal actor;
        actor.username = systemActor;
        actor.tenantId = tenant;
        size_t n;
        void refresh(T)(void delegate(ref T) @safe derive) @safe {
            foreach (item; src.of!T.findAll(tenant)) {
                T after = item;
                derive(after);
                if (after == item) continue;
                src.of!T.save(after);
                n++;
            }
        }
        static foreach (T; NumberedObjects)
            refresh!T((ref T x) @safe { const T empty; numberDerivation!T(actor, empty, x); });
        refresh!Location((ref Location x) @safe { const Location empty; locationDerivation(actor, empty, x); });
        refresh!Equipment((ref Equipment x) @safe { equipmentDerivation(actor, x, x); });
        refresh!FailureMode((ref FailureMode x) @safe { const FailureMode empty; failureModeDerivation(actor, empty, x); });
        refresh!Assessment((ref Assessment x) @safe { const Assessment empty; assessmentDerivation(actor, empty, x); });
        refresh!Instruction((ref Instruction x) @safe { const Instruction empty; instructionDerivation(actor, empty, x); });
        refresh!Indicator((ref Indicator x) @safe { x.status = AspEngine.indicatorStatus(x); });
        // roll-ups after their sources
        refresh!Equipment((ref Equipment x) @safe { deriveRollups(x); });
        auto equipment = src.equipment.findAll(tenant);
        refresh!Location((ref Location x) @safe {
            x.equipmentCount = cast(long) equipment.count!((ref e) => e.locationId == x.id && AspEngine.inService(e.status));
        });
        refresh!Model((ref Model x) @safe {
            x.equipmentCount = cast(long) equipment.count!((ref e) => e.modelId == x.id && AspEngine.inService(e.status));
        });
        return n;
    }

    // --- Housekeeping -----------------------------------------------------------------------------------------

    /// Flags failure modes whose mitigation is overdue, assessments whose review is overdue and equipment whose
    /// maintenance is overdue (the handler is called for each that became overdue), and purges archived assessments
    /// after the retention period.
    HousekeepingResult housekeeping(TenantId tenant, long retentionDays, OverdueHandler onOverdue) {
        HousekeepingResult result;
        immutable now = clock.nowUnix();
        foreach (f; src.failureModes.findAll(tenant)) {
            immutable due = AspEngine.isOverdue(f, now);
            if (f.overdue == due) continue;
            FailureMode after = f;
            after.overdue = due;
            touch(after);
            src.failureModes.save(after);
            if (!due) continue;
            result.overdue++;
            if (onOverdue !is null) onOverdue(tenant, FailureMode.entitySet, f.id, f.id, f.name, f.assignedTo);
        }
        foreach (a; src.assessments.findAll(tenant)) {
            immutable due = AspEngine.isReviewOverdue(a, now);
            if (a.overdue == due) continue;
            Assessment after = a;
            after.overdue = due;
            touch(after);
            src.assessments.save(after);
            if (!due) continue;
            result.overdue++;
            if (onOverdue !is null) onOverdue(tenant, Assessment.entitySet, a.id, a.id, a.name, a.createdBy);
        }
        foreach (e; src.equipment.findAll(tenant)) {
            immutable due = AspEngine.isMaintenanceOverdue(e, now);
            if (e.maintenanceOverdue == due) continue;
            Equipment after = e;
            after.maintenanceOverdue = due;
            touch(after);
            src.equipment.save(after);
            if (!due) continue;
            result.overdue++;
            if (onOverdue !is null) onOverdue(tenant, Equipment.entitySet, e.id, e.equipmentNumber, e.name, "");
        }
        if (retentionDays > 0) {
            immutable limit = clock.iso(now - retentionDays * 86_400);
            foreach (a; src.assessments.findAll(tenant))
                if (a.status == AssessmentStatus.archived && a.modifiedAt < limit && src.assessments.remove(tenant, a.id))
                    result.purged++;
        }
        return result;
    }

    private void touch(T)(ref T item) {
        item.modifiedBy = systemActor;
        item.modifiedAt = clock.nowIso();
    }
}
