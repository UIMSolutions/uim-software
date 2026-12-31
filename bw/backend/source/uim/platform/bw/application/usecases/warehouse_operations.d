/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.usecases.warehouse_operations;

import std.algorithm : canFind, filter, map, max, sort;
import std.array : array, split;
import std.conv : to;
import std.format : format;
import std.string : strip, toUpper;
import vibe.data.json : Json;
import uim.platform.bw.application.dtos;
import uim.platform.bw.application.services;
import uim.platform.bw.domain;
import uim.platform.bw.ports;

@safe:

/// Repositories the warehouse operations read from and post to.
struct WarehouseSources {
    IRepository!InfoObject infoObjects;
    IRepository!DataStoreObject adsos;
    IRepository!CompositeProvider providers;
    IRepository!DataSource dataSources;
    IRepository!Transformation transformations;
    IRepository!DataTransferProcess dtps;
    IRepository!ProcessChain chains;
    IRepository!RunLog runs;
    IRepository!BwQuery queries;
    IRepository!AnalysisAuthorization authorizations;
    IRepository!PlanningObject planning;
    IRepository!ApiDefinition apis;
}

/// True if a user of the tenant has this username (assignment checks).
alias UserExists = bool delegate(TenantId tenant, string username) @safe;

/// A business key (technical name, run number) is unique per entity set and tenant (case-insensitive).
void uniqueRule(T, string field)(IRepository!T repository, const ref T after) if (isEntity!T) {
    auto value = __traits(getMember, after, field).strip.toUpper;
    if (!value.length) return;
    foreach (other; repository.findAll(after.tenantId))
        if (other.id != after.id && __traits(getMember, other, field).strip.toUpper == value)
            throw new ConflictException("error.duplicateKey", [T.entitySet, __traits(getMember, after, field)]);
}

/// Result of a process chain run: the chain run and one entry per step.
struct ChainRunResult {
    RunLog run;
    RunLog[] steps;
}

/// Cross-aggregate rules and the actions of the warehouse:
///
/// * rules (checked before a change is saved): unique technical names, units of key figures are unit InfoObjects,
///   analysis authorizations restrict characteristics and are assigned to users of the tenant, process chain steps
///   are DTPs (active ones for an active chain);
/// * derivations: technical names in upper case, next run of scheduled chains, run numbers and durations;
/// * actions: query execution (analytic engine port), process chain runs (data loads), where-used list and lineage;
/// * scheduler: runs due process chains; housekeeping: run log retention.
///
/// Data loads are simulated: the service manages the warehouse model and its runtime metadata (load requests,
/// record counts, run logs), not the data itself. Query execution goes to the configured analytic engine.
class WarehouseOperationsUseCase {
    private WarehouseSources src;
    private ReferenceRegistry references;
    private IQueryRuntime runtime;
    private IEventPublisher events;
    private IClock clock;
    private UserExists userExists;

    this(WarehouseSources src, ReferenceRegistry references, IQueryRuntime runtime, IEventPublisher events, IClock clock) {
        this.src = src;
        this.references = references;
        this.runtime = runtime;
        this.events = events;
        this.clock = clock;
    }

    /// User directory of the assignment checks (composition root).
    void useDirectory(UserExists check) {
        this.userExists = check;
    }

    /// Kind of the analytic engine ("simulated" | "remote").
    string runtimeKind() const {
        return runtime.kind();
    }

    /// Principal of the scheduler and the housekeeping.
    static Principal systemPrincipal(TenantId tenant) {
        Principal p;
        p.userId = systemActor;
        p.username = systemActor;
        p.displayName = "Process chain scheduler";
        p.tenantId = tenant;
        p.scopes = [Scope.Display, Scope.Edit, Scope.Integrate, Scope.Analyze, Scope.Plan, Scope.Approve];
        return p;
    }

    // --- Rules and derivations ------------------------------------------------------------------------------

    /// Technical names are trimmed and upper case (BW naming convention).
    void normalizeName(T)(const ref Principal actor, const ref T before, ref T after) if (isWarehouseObject!T) {
        after.technicalName = after.technicalName.strip.toUpper;
    }

    /// The unit of a currency / quantity key figure is a unit InfoObject.
    void infoObjectRule(const ref Principal actor, const ref InfoObject before, const ref InfoObject after) {
        if (!after.unitInfoObjectId.length) return;
        InfoObject unit;
        if (src.infoObjects.tryFind(after.tenantId, after.unitInfoObjectId, unit) && unit.infoObjectType != InfoObjectType.unit)
            throw new ValidationException([FieldError("unitInfoObjectId", "validation.unitObject", [unit.technicalName])]);
    }

    /// Analysis authorizations restrict authorization-relevant characteristics and are assigned to users of the tenant.
    void authorizationRule(const ref Principal actor, const ref AnalysisAuthorization before, const ref AnalysisAuthorization after) {
        FieldError[] errors;
        InfoObject io;
        if (src.infoObjects.tryFind(after.tenantId, after.infoObjectId, io) && io.infoObjectType != InfoObjectType.characteristic)
            errors ~= FieldError("infoObjectId", "validation.authCharacteristic", [io.technicalName]);
        if (userExists !is null)
            foreach (u; after.assignedUsers)
                if (!userExists(after.tenantId, u))
                    errors ~= FieldError("assignedUsers", "validation.unknownUser", [u]);
        if (errors.length) throw new ValidationException(errors);
    }

    /// Steps of a process chain are DTPs of the tenant, each once; an active chain only runs active DTPs.
    void chainRule(const ref Principal actor, const ref ProcessChain before, const ref ProcessChain after) {
        FieldError[] errors;
        string[] seen;
        immutable usable = StatusPolicy.isUsable(after.status);
        foreach (step; after.steps) {
            if (seen.canFind(step)) {
                errors ~= FieldError("steps", "validation.stepDuplicate", [step]);
                continue;
            }
            seen ~= step;
            DataTransferProcess dtp;
            if (!src.dtps.tryFind(after.tenantId, step, dtp))
                errors ~= FieldError("steps", "validation.reference", [DataTransferProcess.entitySet, step]);
            else if (usable && !StatusPolicy.isUsable(dtp.status))
                errors ~= FieldError("steps", "validation.dependencyInactive", [dtp.technicalName, dtp.status.to!string]);
        }
        if (after.notifyUser.length && userExists !is null && !userExists(after.tenantId, after.notifyUser))
            errors ~= FieldError("notifyUser", "validation.unknownUser", [after.notifyUser]);
        if (errors.length) throw new ValidationException(errors);
    }

    /// Next run of a scheduled, usable chain (kept while schedule and start time stay the same).
    void chainDerivation(const ref Principal actor, const ref ProcessChain before, ref ProcessChain after) {
        if (!StatusPolicy.isUsable(after.status) || after.schedule == ScheduleType.manual) {
            after.nextRunAt = "";
            return;
        }
        immutable unchanged = before.id.length && before.schedule == after.schedule && before.startTime == after.startTime
            && StatusPolicy.isUsable(before.status) && before.nextRunAt.length;
        if (!unchanged) {
            immutable next = nextRunAfter(after.schedule, after.startTime, clock.nowUnix());
            after.nextRunAt = next == long.min ? "" : clock.iso(next);
        }
    }

    /// Run number (RUN-000001, per tenant) and duration of run log entries.
    void runLogDerivation(const ref Principal actor, const ref RunLog before, ref RunLog after) {
        if (!after.runNumber.strip.length)
            after.runNumber = nextRunNumber(after.tenantId);
        if (!after.startedAt.length)
            after.startedAt = clock.nowIso();
        if (after.finishedAt.length) {
            immutable from = isoToUnix(after.startedAt), to_ = isoToUnix(after.finishedAt);
            if (from != long.min && to_ != long.min && to_ >= from && after.durationMs == 0)
                after.durationMs = (to_ - from) * 1000;
        }
    }

    // --- Query execution ------------------------------------------------------------------------------------

    /// Executes an active query on its provider through the analytic engine and logs the execution.
    /// Payload: { "language": "EN", "variables": { "VAR_YEAR": "2026" } }. All variables of the query are mandatory.
    Json executeQuery(const ref Principal actor, string queryId, Json payload) @trusted {
        requireScope(actor, Scope.Analyze);
        BwQuery query;
        if (!src.queries.tryFind(actor.tenantId, queryId, query))
            throw new NotFoundException(BwQuery.entitySet, queryId);
        if (!StatusPolicy.isUsable(query.status))
            throw new ConflictException("error.notActive", [BwQuery.entitySet, query.technicalName]);
        CompositeProvider provider;
        if (!src.providers.tryFind(actor.tenantId, query.providerId, provider) || !StatusPolicy.isUsable(provider.status))
            throw new ConflictException("error.notActive", [CompositeProvider.entitySet,
                provider.technicalName.length ? provider.technicalName : query.providerId]);

        QueryExecution request;
        request.queryId = query.id;
        request.technicalName = query.technicalName;
        request.providerName = provider.technicalName;
        request.rows = query.rows;
        request.columns = query.columns;
        if (payload.type == Json.Type.object) {
            if (auto lang = "language" in payload)
                if (lang.type == Json.Type.string && lang.get!string.strip.length)
                    request.language = lang.get!string.strip.toUpper;
            if (auto vars = "variables" in payload)
                if (vars.type == Json.Type.object)
                    foreach (string k, v; *vars)
                        request.variables[k] = v.type == Json.Type.string ? v.get!string : v.toString;
        }
        FieldError[] missing;
        foreach (name; listOf(query.variables))
            if (!(name in request.variables) || !request.variables[name].strip.length)
                missing ~= FieldError("variables", "validation.variableMissing", [name]);
        if (missing.length)
            throw new ValidationException(missing);

        auto run = newRun(actor, RunType.queryExecution, BwQuery.entitySet, query.id, query.technicalName, "");
        Json result;
        string failure;
        try
            result = runtime.execute(request);
        catch (Exception e)
            failure = e.msg;
        immutable rows = failure.length || result.type != Json.Type.object || !("rows" in result)
            || result["rows"].type != Json.Type.array ? 0 : result["rows"].length;
        finishRun(run, failure.length ? RunStatus.failed : RunStatus.succeeded, rows, 50 + rows * 2,
            failure.length ? "Analytic engine error: " ~ failure : format("%s row(s) returned", rows));

        query.lastExecutedAt = run.finishedAt;
        query.executionCount++;
        src.queries.save(query);
        if (failure.length)
            throw new ConflictException("error.queryRuntime", [failure]);

        auto info = Json.emptyObject;
        info["id"] = query.id;
        info["technicalName"] = query.technicalName;
        info["name"] = query.name;
        info["provider"] = provider.technicalName;
        result["query"] = info;
        result["runNumber"] = run.runNumber;
        result["runId"] = run.id;
        return result;
    }

    // --- Process chains -------------------------------------------------------------------------------------

    /// Runs an active process chain: every step (DTP) loads its target in order. A step fails if the DTP, its
    /// transformation, source or target is not in productive use; the remaining steps are skipped.
    ChainRunResult runChain(const ref Principal actor, string chainId) {
        requireScope(actor, Scope.Integrate);
        ProcessChain chain;
        if (!src.chains.tryFind(actor.tenantId, chainId, chain))
            throw new NotFoundException(ProcessChain.entitySet, chainId);
        if (!StatusPolicy.isUsable(chain.status))
            throw new ConflictException("error.notActive", [ProcessChain.entitySet, chain.technicalName]);
        if (chain.lastRunStatus == RunStatus.running)
            throw new ConflictException("error.chainRunning", [chain.technicalName]);

        ChainRunResult result;
        result.run = newRun(actor, RunType.processChain, ProcessChain.entitySet, chain.id, chain.technicalName, "");
        chain.lastRunStatus = RunStatus.running;
        src.chains.save(chain);

        long totalRecords, totalMs;
        string failure;
        foreach (index, stepId; chain.steps) {
            auto step = newRun(actor, RunType.dataTransfer, DataTransferProcess.entitySet, stepId, stepId, result.run.id);
            if (failure.length) {
                finishRun(step, RunStatus.warning, 0, 0, "Skipped: an earlier step failed");
                result.steps ~= step;
                continue;
            }
            long records, ms;
            immutable problem = load(actor.tenantId, stepId, chain.runCount + index, step, records, ms);
            if (problem.length) {
                failure = problem;
                finishRun(step, RunStatus.failed, 0, 20, problem);
            } else {
                finishRun(step, RunStatus.succeeded, records, ms, format("%s record(s) loaded", records));
            }
            totalRecords += records;
            totalMs += ms;
            result.steps ~= step;
        }

        immutable outcome = failure.length ? RunStatus.failed : RunStatus.succeeded;
        finishRun(result.run, outcome, totalRecords, totalMs + 100,
            failure.length ? "Failed: " ~ failure : format("%s step(s), %s record(s) loaded", chain.steps.length, totalRecords));

        // Re-read: the chain may have been changed while it ran.
        ProcessChain current;
        if (src.chains.tryFind(actor.tenantId, chain.id, current)) {
            current.lastRunStatus = outcome;
            current.lastRunAt = result.run.finishedAt;
            current.runCount++;
            if (StatusPolicy.isUsable(current.status) && current.schedule != ScheduleType.manual) {
                immutable next = nextRunAfter(current.schedule, current.startTime, clock.nowUnix());
                current.nextRunAt = next == long.min ? "" : clock.iso(next);
            }
            src.chains.save(current);
        }
        if (events !is null)
            events.publish(DomainEvent("process-chains.run", actor.tenantId, chain.id, actor.username, clock.nowIso(),
                toJson(result.run), "", toJson(chain)));
        return result;
    }

    /// Run history of an object (chain runs of a chain, executions of a query, loads of a DTP), newest first.
    RunLog[] runsOf(const ref Principal actor, string objectId, size_t top = 20) {
        requireScope(actor, Scope.Display);
        auto all = src.runs.findAll(actor.tenantId);
        bool[string] own;
        foreach (ref r; all)
            if (r.objectId == objectId) own[r.id] = true;
        // the object's own runs plus the step runs of its chain runs
        auto runs = all.filter!(r => r.id in own || (r.parentRunId.length && r.parentRunId in own)).array;
        runs.sort!((a, b) => a.startedAt != b.startedAt ? a.startedAt > b.startedAt : a.runNumber > b.runNumber);
        return runs.length > top ? runs[0 .. top] : runs;
    }

    /// Runs the due scheduled chains of a tenant (scheduler). Returns the number of started runs.
    size_t runDueChains(TenantId tenant) {
        auto system = systemPrincipal(tenant);
        immutable now = clock.nowUnix();
        size_t started;
        foreach (chain; src.chains.findAll(tenant)) {
            if (!StatusPolicy.isUsable(chain.status) || chain.schedule == ScheduleType.manual
                    || chain.lastRunStatus == RunStatus.running || !chain.nextRunAt.length)
                continue;
            immutable due = isoToUnix(chain.nextRunAt);
            if (due == long.min || due > now)
                continue;
            try {
                runChain(system, chain.id);
                started++;
            } catch (BwException e) {
                // a chain that cannot run is reported through its run log / status; keep scheduling the others
            }
        }
        return started;
    }

    /// Deletes finished run log entries older than the retention of the tenant. Returns the number of entries.
    size_t purgeRuns(TenantId tenant, long retentionDays) {
        if (retentionDays <= 0) return 0;
        immutable cutoff = clock.nowUnix() - retentionDays * 86_400;
        size_t purged;
        foreach (run; src.runs.findAll(tenant)) {
            if (!StatusPolicy.isTerminal(run.status)) continue;
            immutable at = isoToUnix(run.finishedAt.length ? run.finishedAt : run.createdAt);
            if (at != long.min && at < cutoff && src.runs.remove(tenant, run.id))
                purged++;
        }
        return purged;
    }

    // --- Where-used and lineage -----------------------------------------------------------------------------

    /// Objects that use the given object: { entitySet, id, label, total, items: [{ entitySet, id, label, status, field }] }.
    Json whereUsed(const ref Principal actor, string entitySet, string id) {
        requireScope(actor, Scope.Display);
        requireObject(actor, entitySet, id);
        auto items = Json.emptyArray;
        foreach (u; references.usages(entitySet, actor.tenantId, id))
            items ~= usageJson(u.entitySet, u.id, u.label, u.status, u.field);
        auto j = Json.emptyObject;
        j["entitySet"] = entitySet;
        j["id"] = id;
        j["label"] = references.labelOf(entitySet, actor.tenantId, id);
        j["total"] = cast(long) items.length;
        j["items"] = items;
        return j;
    }

    /// Lineage of an object up to `depth` levels in both directions: what it uses (dependencies) and what uses it.
    /// { root, nodes: [{ key, entitySet, id, label, status, level, direction }], edges: [{ from, to, field }] }
    /// Edges point from the using object to the used one; `level` is negative for dependencies.
    Json lineage(const ref Principal actor, string entitySet, string id, int depth = 3) {
        requireScope(actor, Scope.Display);
        requireObject(actor, entitySet, id);
        if (depth < 1) depth = 1;
        if (depth > 6) depth = 6;
        immutable tenant = actor.tenantId;

        bool[string] seen;
        auto nodes = Json.emptyArray, edges = Json.emptyArray;
        void node(string set, string oid, int level, string direction) {
            immutable key = set ~ "/" ~ oid;
            if (key in seen) return;
            seen[key] = true;
            auto n = Json.emptyObject;
            n["key"] = key;
            n["entitySet"] = set;
            n["id"] = oid;
            n["label"] = references.labelOf(set, tenant, oid);
            n["status"] = references.statusOf(set, tenant, oid);
            n["level"] = level;
            n["direction"] = direction;
            nodes ~= n;
        }
        void edge(string from, string to_, string field) {
            auto e = Json.emptyObject;
            e["from"] = from;
            e["to"] = to_;
            e["field"] = field;
            edges ~= e;
        }

        node(entitySet, id, 0, "root");
        // Dependencies (breadth first).
        string[2][] frontier = [[entitySet, id]];
        foreach (level; 1 .. depth + 1) {
            string[2][] next;
            foreach (item; frontier)
                foreach (r; references.referencesFrom(item[0], tenant, item[1])) {
                    immutable key = r.entitySet ~ "/" ~ r.id;
                    edge(item[0] ~ "/" ~ item[1], key, r.field);
                    if (key !in seen) {
                        node(r.entitySet, r.id, -level, "uses");
                        next ~= [r.entitySet, r.id];
                    }
                }
            frontier = next;
        }
        // Consumers.
        frontier = [[entitySet, id]];
        foreach (level; 1 .. depth + 1) {
            string[2][] next;
            foreach (item; frontier)
                foreach (u; references.usages(item[0], tenant, item[1])) {
                    if (u.entitySet == RunLog.entitySet) continue;
                    immutable key = u.entitySet ~ "/" ~ u.id;
                    edge(key, item[0] ~ "/" ~ item[1], u.field);
                    if (key !in seen) {
                        node(u.entitySet, u.id, level, "usedBy");
                        next ~= [u.entitySet, u.id];
                    }
                }
            frontier = next;
        }
        auto j = Json.emptyObject;
        j["root"] = entitySet ~ "/" ~ id;
        j["nodes"] = nodes;
        j["edges"] = edges;
        return j;
    }

    // --- Internals ------------------------------------------------------------------------------------------

    private void requireObject(const ref Principal actor, string entitySet, string id) {
        if (!references.knows(entitySet))
            throw new NotFoundException("route", entitySet);
        if (!references.exists(entitySet, actor.tenantId, id))
            throw new NotFoundException(entitySet, id);
    }

    /// Simulated load of one DTP. Returns a problem text, empty on success.
    private string load(TenantId tenant, string dtpId, long seed, ref RunLog step, out long records, out long ms) {
        DataTransferProcess dtp;
        if (!src.dtps.tryFind(tenant, dtpId, dtp))
            return "DTP " ~ dtpId ~ " does not exist";
        step.objectName = dtp.technicalName;
        if (!StatusPolicy.isUsable(dtp.status))
            return "DTP " ~ dtp.technicalName ~ " is not active";
        Transformation tr;
        if (!src.transformations.tryFind(tenant, dtp.transformationId, tr) || !StatusPolicy.isUsable(tr.status))
            return "Transformation " ~ (tr.technicalName.length ? tr.technicalName : dtp.transformationId) ~ " of DTP "
                ~ dtp.technicalName ~ " is not active";
        DataSource source;
        if (!src.dataSources.tryFind(tenant, tr.sourceId, source) || !StatusPolicy.isUsable(source.status))
            return "Data source " ~ (source.technicalName.length ? source.technicalName : tr.sourceId) ~ " is not active";
        if (source.sourceType != SourceType.file && !source.endpoint.strip.length)
            return "Data source " ~ source.technicalName ~ " has no endpoint (connection to " ~ source.sourceSystem
                ~ ") maintained";
        DataStoreObject target;
        if (!src.adsos.tryFind(tenant, tr.targetId, target) || !StatusPolicy.isUsable(target.status))
            return "Target " ~ (target.technicalName.length ? target.technicalName : tr.targetId) ~ " is not active";

        // Deterministic volume per DTP and run (FNV-1a), full loads replace, deltas add.
        uint h = 2_166_136_261;
        foreach (c; dtp.id ~ "#" ~ seed.to!string) { h ^= c; h *= 16_777_619; }
        immutable full = dtp.extractionMode != DeltaMethod.delta;
        records = full ? 20_000 + h % 80_000 : 200 + h % 5_000;
        ms = 300 + records / 40;
        immutable now = clock.nowIso();

        dtp.lastRunStatus = RunStatus.succeeded;
        dtp.lastRunAt = now;
        dtp.lastRecords = records;
        src.dtps.save(dtp);
        target.recordCount = full ? records : target.recordCount + records;
        target.lastLoadedAt = now;
        src.adsos.save(target);
        source.lastExtractedAt = now;
        src.dataSources.save(source);
        return "";
    }

    private RunLog newRun(const ref Principal actor, RunType type, string set, string objectId, string name, string parent) {
        RunLog run;
        run.tenantId = actor.tenantId;
        run.runNumber = nextRunNumber(actor.tenantId);
        run.id = run.runNumber;   // unique per tenant; repository keys are tenant scoped
        run.runType = type;
        run.objectSet = set;
        run.objectId = objectId;
        run.objectName = name;
        run.parentRunId = parent;
        run.status = RunStatus.running;
        run.startedAt = clock.nowIso();
        run.createdBy = actor.username;
        run.createdAt = run.startedAt;
        run.modifiedBy = run.createdBy;
        run.modifiedAt = run.createdAt;
        src.runs.save(run);
        return run;
    }

    private void finishRun(ref RunLog run, RunStatus status, long records, long ms, string message) {
        run.status = status;
        run.records = records;
        run.durationMs = ms;
        run.message = message;
        immutable started = isoToUnix(run.startedAt);
        run.finishedAt = started == long.min ? clock.nowIso() : clock.iso(started + (ms + 999) / 1000);
        run.modifiedAt = clock.nowIso();
        src.runs.save(run);
    }

    private string nextRunNumber(TenantId tenant) {
        long highest;
        foreach (r; src.runs.findAll(tenant))
            if (r.runNumber.length > 4 && r.runNumber[0 .. 4] == "RUN-") {
                try highest = max(highest, r.runNumber[4 .. $].to!long);
                catch (Exception) {}
            }
        return format("RUN-%06d", highest + 1);
    }

    private static string[] listOf(string csv) {
        return csv.split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
    }

    private static Json usageJson(string set, string id, string label, string status, string field) {
        auto j = Json.emptyObject;
        j["entitySet"] = set;
        j["id"] = id;
        j["label"] = label;
        j["status"] = status;
        j["field"] = field;
        return j;
    }
}
