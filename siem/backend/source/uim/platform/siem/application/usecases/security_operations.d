/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.application.usecases.security_operations;

import std.algorithm : canFind, filter, map, max, min, sort;
import std.array : array, join, split;
import std.conv : to;
import std.string : strip, toLower;
import vibe.core.log : logInfo;
import vibe.data.json : Json;
import uim.platform.siem.application.dtos;
import uim.platform.siem.application.services;
import uim.platform.siem.domain;
import uim.platform.siem.ports;

@safe:

/// Repositories the security operations read from and post to.
struct SecuritySources {
    IRepository!Asset assets;
    IRepository!ThreatIndicator indicators;
    IRepository!CorrelationRule rules;
    IRepository!SecurityEvent events;
    IRepository!Alert alerts;
    IRepository!Incident incidents;
}

/// Correlation engine settings (configuration "detection").
struct DetectionPolicy {
    long alertDedupMinutes = 60;   /// a match extends the open alert of the same rule and group within this time
    long lookbackMinutes = 1440;   /// events considered by threshold rules and rule tests
    size_t maxBatch = 1000;        /// events per ingestion call
}

/// True if a user of the tenant has this username (assignee checks).
alias UserExists = bool delegate(TenantId tenant, string username) @safe;

/// Result of the housekeeping of one tenant.
struct HousekeepingResult {
    size_t expiredIndicators;
    size_t breachedIncidents;
    size_t purgedEvents;
}

/// Cross-aggregate rules, the correlation engine and the actions of the security operations center:
///
/// * rules (checked before a change is saved): unique keys (asset tag, rule code, indicator type + value),
///   assignees and lead analysts are users of the tenant, alerts are only escalated into active incidents;
/// * derivations: alert and incident numbers, asset of an event (by IP address / host name), risk score of an
///   alert, SLA due date of an incident, lead analyst;
/// * correlation (triggered by every received event): rule hits, threshold windows, threat indicator sightings,
///   raising or extending alerts, event status;
/// * follow-ups: closing an incident resolves its alerts, deleting it returns them to investigation;
/// * actions: ingestion, assignment, escalation, incident timeline, asset risk, rule dry-run, indicator
///   sightings; housekeeping: indicator expiry, SLA breaches, event retention.
class SecurityOperationsUseCase {
    private SecuritySources src;
    private DetectionPolicy policy;
    private IManageEntities!SecurityEvent eventUseCase;
    private IManageEntities!Alert alertUseCase;
    private IManageEntities!Incident incidentUseCase;
    private UserExists userExists;
    private IClock clock;

    this(SecuritySources src, DetectionPolicy policy, IClock clock) {
        this.src = src;
        this.policy = policy;
        this.clock = clock;
    }

    /// Interactors used to create events, alerts and incidents with all their rules (composition root).
    void useInteractors(IManageEntities!SecurityEvent events, IManageEntities!Alert alerts, IManageEntities!Incident incidents) {
        this.eventUseCase = events;
        this.alertUseCase = alerts;
        this.incidentUseCase = incidents;
    }

    /// User directory of the assignee checks (composition root).
    void useDirectory(UserExists check) {
        this.userExists = check;
    }

    const(DetectionPolicy) settings() const {
        return policy;
    }

    /// Principal of the correlation engine and the housekeeping.
    static Principal systemPrincipal(TenantId tenant) {
        Principal p;
        p.userId = systemActor;
        p.username = systemActor;
        p.displayName = "Correlation engine";
        p.tenantId = tenant;
        p.scopes = [Scope.Display, Scope.Edit, Scope.Respond, Scope.Engineer, Scope.Approve];
        return p;
    }

    // --- Ingestion and correlation --------------------------------------------------------------------------

    /// Ingests a batch of events (POST /api/v1/siem/ingest): a JSON array, {"events": [...]} or one event.
    /// Every event runs through the event interactor (validation, asset derivation) and the correlation.
    /// Invalid events are reported per index; the valid ones are accepted.
    Json ingest(const ref Principal actor, Json payload) @trusted {
        requireScope(actor, Scope.Edit);
        Json[] records;
        if (payload.type == Json.Type.array)
            foreach (r; payload.byValue) records ~= r;
        else if (payload.type == Json.Type.object && "events" in payload && payload["events"].type == Json.Type.array)
            foreach (r; payload["events"].byValue) records ~= r;
        else if (payload.type == Json.Type.object)
            records ~= payload;
        if (!records.length)
            throw new ValidationException([FieldError("events", "validation.required")]);
        if (records.length > policy.maxBatch)
            throw new ValidationException([FieldError("events", "validation.batchSize", [policy.maxBatch.to!string])]);
        auto accepted = Json.emptyArray, rejected = Json.emptyArray;
        string[] alertIds;
        foreach (i, record; records) {
            try {
                auto created = eventUseCase.create(actor, record);
                SecurityEvent e;
                if (!src.events.tryFind(actor.tenantId, created.id, e)) e = created;
                auto j = Json.emptyObject;
                j["id"] = e.id;
                j["status"] = e.status.to!string;
                j["alertId"] = e.alertId;
                j["assetId"] = e.assetId;
                accepted ~= j;
                if (e.alertId.length && !alertIds.canFind(e.alertId)) alertIds ~= e.alertId;
            } catch (SiemException ex) {
                auto j = Json.emptyObject;
                j["index"] = cast(long) i;
                j["messageKey"] = ex.messageKey;
                auto fields = Json.emptyArray;
                foreach (f; ex.fieldErrors) {
                    auto fe = Json.emptyObject;
                    fe["field"] = f.field;
                    fe["messageKey"] = f.messageKey;
                    fields ~= fe;
                }
                j["fieldErrors"] = fields;
                rejected ~= j;
            }
        }
        auto j = Json.emptyObject;
        j["received"] = cast(long) records.length;
        j["accepted"] = cast(long) accepted.length;
        j["rejected"] = cast(long) rejected.length;
        j["alerts"] = cast(long) alertIds.length;
        j["events"] = accepted;
        j["errors"] = rejected;
        return j;
    }

    /// Correlates a newly received event (subscription "security-events.created"): evaluates the rules and
    /// the threat indicators of the tenant, raises or extends alerts and records the outcome on the event.
    void correlate(SecurityEvent e) {
        if (e.status != EventStatus.received)
            return;   // imported in another state (e.g. archived history): evidence only
        immutable tenant = e.tenantId;
        immutable now = clock.nowIso();
        string[] ruleCodes, iocValues;
        string firstAlert;

        auto rules = src.rules.findAll(tenant).filter!(r => DetectionEngine.evaluates(r.status)).array;
        rules.sort!((a, b) => a.ruleCode < b.ruleCode);
        SecurityEvent[] history;
        if (rules.canFind!(r => r.ruleType == RuleType.threshold))
            history = recentEvents(tenant, e.timestamp);
        foreach (rule; rules) {
            if (!DetectionEngine.matches(rule, e)) continue;
            ruleCodes ~= rule.ruleCode;
            rule.hitCount++;
            immutable n = rule.ruleType == RuleType.threshold ? DetectionEngine.countInWindow(rule, history, e) : 1;
            if (DetectionEngine.fires(rule, n)) {
                bool created;
                auto alert = raise(e, rule.severity, rule.name, rule.id, "", DetectionEngine.groupKey(rule.groupBy, e),
                    rule.mitreTactic, rule.mitreTechnique, rule.description, n, created);
                if (created) rule.alertCount++;
                rule.lastTriggeredAt = now;
                if (!firstAlert.length) firstAlert = alert.id;
            }
            src.rules.save(rule);   // counters only: the last change of the engineer stays visible
        }

        // Threat intelligence: the first enabled threat intelligence rule contributes severity and MITRE mapping.
        CorrelationRule intel;
        bool hasIntel;
        foreach (r; rules)
            if (r.ruleType == RuleType.threatIntel && r.status == RuleStatus.enabled) {
                intel = r;
                hasIntel = true;
                break;
            }
        foreach (ind; src.indicators.findAll(tenant)) {
            if (!DetectionEngine.sighted(ind, e, now)) continue;
            iocValues ~= ind.value;
            ind.hitCount++;
            ind.lastSeenAt = now;
            src.indicators.save(ind);
            immutable severity = hasIntel ? max(intel.severity, ind.severity) : ind.severity;
            auto title = "IOC " ~ ind.indicatorType.to!string ~ ": " ~ ind.value
                ~ (ind.threatActor.length ? " (" ~ ind.threatActor ~ ")" : "");
            bool created;
            auto alert = raise(e, severity, title, hasIntel ? intel.id : "", ind.id, ind.value,
                hasIntel ? intel.mitreTactic : "", hasIntel ? intel.mitreTechnique : "", ind.description, 1, created);
            if (hasIntel) {
                CorrelationRule current;
                if (src.rules.tryFind(tenant, intel.id, current)) {
                    current.hitCount++;
                    if (created) current.alertCount++;
                    current.lastTriggeredAt = now;
                    src.rules.save(current);
                }
            }
            if (!firstAlert.length) firstAlert = alert.id;
        }

        if (e.assetId.length) {
            Asset asset;
            if (src.assets.tryFind(tenant, e.assetId, asset) && asset.lastSeenAt < e.timestamp) {
                asset.lastSeenAt = e.timestamp;
                src.assets.save(asset);
            }
        }

        SecurityEvent current;
        if (!src.events.tryFind(tenant, e.id, current)) current = e;
        current.matchedRules = ruleCodes.join(",");
        current.matchedIndicators = iocValues.join(",");
        current.alertId = firstAlert;
        current.status = firstAlert.length ? EventStatus.correlated : EventStatus.processed;
        stamp(current);
        src.events.save(current);
    }

    // --- Actions and queries --------------------------------------------------------------------------------

    /// Assigns an alert (POST /alerts/:id/assign {assignee}); empty assignee: the caller. Open alerts become
    /// acknowledged.
    Alert assign(const ref Principal actor, AlertId id, string assignee) {
        requireScope(actor, Scope.Edit);
        auto who = assignee.strip.toLower;
        if (!who.length) who = actor.username;
        auto alert = alertUseCase.get(actor, id);
        auto payload = Json.emptyObject;
        payload["assignedTo"] = who;
        if (alert.status == AlertStatus.open)
            payload["status"] = AlertStatus.acknowledged.to!string;
        return alertUseCase.update(actor, id, payload);
    }

    /// Escalates alerts into an incident (POST /alerts/escalate {alertIds, incidentId?, title?, category?, summary?}).
    /// Without incidentId a new incident is opened with the highest severity of the alerts. The alerts become
    /// escalated; the incident gets their count and affected assets.
    Incident escalate(const ref Principal actor, Json payload) @trusted {
        requireScope(actor, Scope.Respond);
        string[] ids;
        if (auto p = "alertIds" in payload) {
            if (p.type == Json.Type.array)
                foreach (v; p.byValue) { if (v.type == Json.Type.string) ids ~= v.get!string; }
            else if (p.type == Json.Type.string)
                foreach (v; p.get!string.split(",")) if (v.strip.length) ids ~= v.strip;
        }
        if (!ids.length)
            throw new ValidationException([FieldError("alertIds", "validation.required")]);
        Alert[] alerts;
        foreach (id; ids) {
            Alert a;
            if (!src.alerts.tryFind(actor.tenantId, id, a))
                throw new NotFoundException(Alert.entitySet, id);
            if (!DetectionEngine.isOpen(a.status))
                throw new ConflictException("error.alertNotEscalatable", [a.alertNumber, a.status.to!string]);
            alerts ~= a;
        }

        Incident incident;
        auto incidentId = text(payload, "incidentId");
        if (incidentId.length) {
            if (!src.incidents.tryFind(actor.tenantId, incidentId, incident))
                throw new NotFoundException(Incident.entitySet, incidentId);
            if (!DetectionEngine.isActive(incident.status))
                throw new ConflictException("error.incidentClosed", [incident.incidentNumber]);
        } else {
            auto severity = Severity.informational;
            string earliest;
            string[] tactics;
            foreach (ref a; alerts) {
                severity = max(severity, a.severity);
                if (a.firstSeenAt.length && (!earliest.length || a.firstSeenAt < earliest)) earliest = a.firstSeenAt;
                if (a.mitreTactic.length && !tactics.canFind(a.mitreTactic)) tactics ~= a.mitreTactic;
            }
            auto p = Json.emptyObject;
            auto title = text(payload, "title");
            if (!title.length)
                title = alerts[0].title ~ (alerts.length > 1 ? " (+" ~ (alerts.length - 1).to!string ~ ")" : "");
            p["title"] = title;
            p["severity"] = severity.to!string;
            p["mitreTactics"] = tactics.join(", ");
            if (earliest.length) p["detectedAt"] = earliest;
            foreach (key; ["category", "summary", "attackVector", "leadAnalyst"])
                if (text(payload, key).length) p[key] = text(payload, key);
            incident = incidentUseCase.create(actor, p);
        }

        immutable now = clock.nowIso();
        foreach (a; alerts) {
            a.status = AlertStatus.escalated;
            a.incidentId = incident.id;
            if (!a.assignedTo.length) a.assignedTo = actor.username;
            if (!a.acknowledgedAt.length) {
                a.acknowledgedBy = actor.username;
                a.acknowledgedAt = now;
            }
            a.modifiedBy = actor.username;
            a.modifiedAt = now;
            src.alerts.save(a);
        }
        refreshIncident(actor.tenantId, incident.id);
        src.incidents.tryFind(actor.tenantId, incident.id, incident);
        logInfo("%s escalated %s alert(s) into incident %s", actor.username, alerts.length, incident.incidentNumber);
        return incident;
    }

    /// Chronology of an incident: its phases, the escalated alerts and their events.
    Json incidentTimeline(const ref Principal actor, IncidentId id) {
        auto incident = incidentUseCase.get(actor, id);
        auto alerts = src.alerts.findAll(actor.tenantId).filter!(a => a.incidentId == id).array;
        alerts.sort!((a, b) => a.firstSeenAt < b.firstSeenAt);
        auto alertIds = alerts.map!(a => a.id).array;
        auto events = src.events.findAll(actor.tenantId).filter!(e => alertIds.canFind(e.alertId)).array;
        events.sort!((a, b) => a.timestamp < b.timestamp);
        if (events.length > 200) events = events[$ - 200 .. $];

        Json[] entries;
        void entry(string time, string kind, string title, string severity, string entitySet, string entityId, string actorName) {
            if (!time.length) return;
            auto j = Json.emptyObject;
            j["time"] = time;
            j["kind"] = kind;
            j["title"] = title;
            j["severity"] = severity;
            j["entitySet"] = entitySet;
            j["id"] = entityId;
            j["actor"] = actorName;
            entries ~= j;
        }

        immutable sev = incident.severity.to!string;
        entry(incident.detectedAt, "incidentDetected", incident.title, sev, Incident.entitySet, incident.id, incident.createdBy);
        entry(incident.containedAt, "incidentContained", incident.title, sev, Incident.entitySet, incident.id, "");
        entry(incident.closedAt, "incidentClosed", incident.title, sev, Incident.entitySet, incident.id, incident.closedBy);
        foreach (ref a; alerts) {
            entry(a.firstSeenAt, "alertRaised", a.alertNumber ~ " · " ~ a.title, a.severity.to!string, Alert.entitySet, a.id, a.createdBy);
            entry(a.acknowledgedAt, "alertAcknowledged", a.alertNumber, a.severity.to!string, Alert.entitySet, a.id, a.acknowledgedBy);
        }
        foreach (ref e; events)
            entry(e.timestamp, "event", e.message, e.severity.to!string, SecurityEvent.entitySet, e.id, e.username);
        entries.sort!((a, b) => a["time"].get!string < b["time"].get!string);

        auto j = Json.emptyObject;
        j["incident"] = toJson(incident);
        auto aj = Json.emptyArray;
        foreach (ref a; alerts) aj ~= toJson(a);
        j["alerts"] = aj;
        j["eventCount"] = cast(long) events.length;
        auto ej = Json.emptyArray;
        foreach (x; entries) ej ~= x;
        j["entries"] = ej;
        return j;
    }

    /// Risk view of an asset: open alerts, active incidents, recent events and the resulting risk score.
    Json assetRisk(const ref Principal actor, AssetId id) {
        requireScope(actor, Scope.Display);
        Asset asset;
        if (!src.assets.tryFind(actor.tenantId, id, asset))
            throw new NotFoundException(Asset.entitySet, id);
        auto open = src.alerts.findAll(actor.tenantId)
            .filter!(a => a.assetId == id && (DetectionEngine.isOpen(a.status) || a.status == AlertStatus.escalated)).array;
        open.sort!((a, b) => a.riskScore > b.riskScore);
        immutable since = clock.nowUnix() - 86_400;
        long recent;
        foreach (e; src.events.findAll(actor.tenantId))
            if (e.assetId == id && isoToUnix(e.timestamp) >= since) recent++;
        long incidents;
        foreach (i; src.incidents.findAll(actor.tenantId))
            if (DetectionEngine.isActive(i.status) && i.affectedAssets.split(",").map!(s => s.strip).canFind(asset.assetTag))
                incidents++;
        auto j = Json.emptyObject;
        j["assetId"] = id;
        j["assetTag"] = asset.assetTag;
        j["criticality"] = asset.criticality.to!string;
        j["riskScore"] = open.length ? open[0].riskScore : 0;
        j["openAlerts"] = cast(long) open.length;
        j["activeIncidents"] = incidents;
        j["eventsLast24h"] = recent;
        j["lastSeenAt"] = asset.lastSeenAt;
        auto arr = Json.emptyArray;
        foreach (ref a; open.length > 10 ? open[0 .. 10] : open) {
            auto x = Json.emptyObject;
            x["id"] = a.id;
            x["alertNumber"] = a.alertNumber;
            x["title"] = a.title;
            x["severity"] = a.severity.to!string;
            x["riskScore"] = a.riskScore;
            x["status"] = a.status.to!string;
            arr ~= x;
        }
        j["alerts"] = arr;
        return j;
    }

    /// Dry run of a rule against the stored events of the lookback window, as if it were enabled.
    Json testRule(const ref Principal actor, CorrelationRuleId id) {
        requireScope(actor, Scope.Engineer);
        CorrelationRule rule;
        if (!src.rules.tryFind(actor.tenantId, id, rule))
            throw new NotFoundException(CorrelationRule.entitySet, id);
        rule.status = RuleStatus.enabled;
        auto events = recentEvents(actor.tenantId, clock.nowIso());
        auto matched = events.filter!(e => DetectionEngine.matches(rule, e)).array;
        matched.sort!((a, b) => a.timestamp > b.timestamp);
        long[string] perGroup;
        bool[string] fires;
        foreach (ref e; matched) {
            immutable key = DetectionEngine.groupKey(rule.groupBy, e);
            perGroup[key]++;
            immutable n = rule.ruleType == RuleType.threshold ? DetectionEngine.countInWindow(rule, matched, e) : 1;
            if (DetectionEngine.fires(rule, n)) fires[key] = true;
        }
        auto groups = Json.emptyArray;
        auto keys = perGroup.keys;
        keys.sort!((a, b) => perGroup[a] > perGroup[b]);
        foreach (k; keys.length > 20 ? keys[0 .. 20] : keys) {
            auto g = Json.emptyObject;
            g["key"] = k;
            g["events"] = perGroup[k];
            g["fires"] = (k in fires) !is null;
            groups ~= g;
        }
        auto samples = Json.emptyArray;
        foreach (ref e; matched.length > 10 ? matched[0 .. 10] : matched) {
            auto s = Json.emptyObject;
            s["id"] = e.id;
            s["timestamp"] = e.timestamp;
            s["message"] = e.message;
            s["groupKey"] = DetectionEngine.groupKey(rule.groupBy, e);
            samples ~= s;
        }
        auto j = Json.emptyObject;
        j["ruleId"] = id;
        j["lookbackMinutes"] = policy.lookbackMinutes;
        j["evaluated"] = cast(long) events.length;
        j["matched"] = cast(long) matched.length;
        j["alerts"] = cast(long) fires.length;
        j["groups"] = groups;
        j["samples"] = samples;
        return j;
    }

    /// Stored events that show the indicator (retro hunt), newest first, as if it were active.
    Json indicatorSightings(const ref Principal actor, ThreatIndicatorId id) {
        requireScope(actor, Scope.Display);
        ThreatIndicator ind;
        if (!src.indicators.tryFind(actor.tenantId, id, ind))
            throw new NotFoundException(ThreatIndicator.entitySet, id);
        ind.status = IndicatorStatus.active;
        ind.validUntil = "";
        immutable now = clock.nowIso();
        auto hits = src.events.findAll(actor.tenantId).filter!(e => DetectionEngine.sighted(ind, e, now)).array;
        hits.sort!((a, b) => a.timestamp > b.timestamp);
        auto arr = Json.emptyArray;
        foreach (ref e; hits.length > 50 ? hits[0 .. 50] : hits) {
            auto s = Json.emptyObject;
            s["id"] = e.id;
            s["timestamp"] = e.timestamp;
            s["message"] = e.message;
            s["sourceIp"] = e.sourceIp;
            s["destinationIp"] = e.destinationIp;
            s["hostname"] = e.hostname;
            s["alertId"] = e.alertId;
            arr ~= s;
        }
        auto j = Json.emptyObject;
        j["indicatorId"] = id;
        j["total"] = cast(long) hits.length;
        j["events"] = arr;
        return j;
    }

    // --- Rules ------------------------------------------------------------------------------------------------

    /// Business keys are unique per tenant: asset tag, rule code.
    void uniqueRule(T, string field)(const ref Principal actor, const ref T before, const ref T after) {
        auto value = __traits(getMember, after, field).strip.toLower;
        if (!value.length) return;
        foreach (other; repo!T.findAll(after.tenantId))
            if (other.id != after.id && __traits(getMember, other, field).strip.toLower == value)
                throw new ConflictException("error.duplicateKey", [T.entitySet, __traits(getMember, after, field)]);
    }

    /// One indicator per type and value.
    void indicatorRule(const ref Principal actor, const ref ThreatIndicator before, const ref ThreatIndicator after) {
        auto value = after.value.strip.toLower;
        foreach (other; src.indicators.findAll(after.tenantId))
            if (other.id != after.id && other.indicatorType == after.indicatorType && other.value.strip.toLower == value)
                throw new ConflictException("error.duplicateKey", [ThreatIndicator.entitySet, after.value]);
    }

    /// Assignees are users of the tenant; alerts are escalated only into active incidents.
    void alertRule(const ref Principal actor, const ref Alert before, const ref Alert after) {
        if (after.assignedTo != before.assignedTo)
            requireUser(after.tenantId, after.assignedTo, "assignedTo");
        if (after.incidentId.length && after.incidentId != before.incidentId) {
            Incident incident;
            if (src.incidents.tryFind(after.tenantId, after.incidentId, incident) && !DetectionEngine.isActive(incident.status))
                throw new ConflictException("error.incidentClosed", [incident.incidentNumber]);
        }
    }

    /// Lead analysts are users of the tenant.
    void incidentRule(const ref Principal actor, const ref Incident before, const ref Incident after) {
        if (after.leadAnalyst != before.leadAnalyst)
            requireUser(after.tenantId, after.leadAnalyst, "leadAnalyst");
    }

    // --- Derivations ------------------------------------------------------------------------------------------

    /// Received time and asset of a new event (by IP address or host name).
    void eventDerivation(const ref Principal actor, const ref SecurityEvent before, ref SecurityEvent after) {
        if (before.id.length) return;
        after.receivedAt = clock.nowIso();
        if (!after.assetId.length)
            after.assetId = assetOf(after);
    }

    /// Alert number, first / last seen and the risk score.
    void alertDerivation(const ref Principal actor, const ref Alert before, ref Alert after) {
        if (!after.alertNumber.strip.length) after.alertNumber = after.id;
        if (!after.firstSeenAt.length) after.firstSeenAt = before.id.length ? before.createdAt : clock.nowIso();
        if (!after.lastSeenAt.length) after.lastSeenAt = after.firstSeenAt;
        after.riskScore = risk(after);
    }

    /// Incident number, detection time, lead analyst and the SLA due date of the severity.
    void incidentDerivation(const ref Principal actor, const ref Incident before, ref Incident after) {
        if (!after.incidentNumber.strip.length) after.incidentNumber = after.id;
        if (!after.detectedAt.length) after.detectedAt = before.id.length && before.detectedAt.length ? before.detectedAt : clock.nowIso();
        if (!before.id.length && !after.leadAnalyst.length && actor.username != systemActor)
            after.leadAnalyst = actor.username;
        if (after.status != IncidentStatus.closed) {
            after.slaDueAt = slaDue(after);
            if (isoToUnix(after.slaDueAt) > clock.nowUnix()) after.slaBreached = false;
        }
    }

    // --- Follow-ups (domain events) ---------------------------------------------------------------------------

    /// A closed incident resolves its escalated alerts.
    void incidentClosed(Incident incident) {
        foreach (a; src.alerts.findAll(incident.tenantId)) {
            if (a.incidentId != incident.id || a.status != AlertStatus.escalated) continue;
            a.status = AlertStatus.resolved;
            if (!a.resolution.length) a.resolution = "Resolved with incident " ~ incident.incidentNumber;
            a.resolvedBy = incident.closedBy;
            a.resolvedAt = incident.closedAt.length ? incident.closedAt : clock.nowIso();
            stamp(a);
            src.alerts.save(a);
        }
    }

    /// A deleted incident returns its alerts to investigation.
    void incidentWithdrawn(Incident incident) {
        foreach (a; src.alerts.findAll(incident.tenantId)) {
            if (a.incidentId != incident.id) continue;
            a.incidentId = "";
            if (a.status == AlertStatus.escalated) a.status = AlertStatus.investigating;
            stamp(a);
            src.alerts.save(a);
        }
    }

    /// Risk scores follow the criticality of the asset.
    void assetChanged(Asset asset) {
        foreach (a; src.alerts.findAll(asset.tenantId)) {
            if (a.assetId != asset.id || !(DetectionEngine.isOpen(a.status) || a.status == AlertStatus.escalated)) continue;
            immutable score = risk(a);
            if (score == a.riskScore) continue;
            a.riskScore = score;
            stamp(a);
            src.alerts.save(a);
        }
    }

    // --- Housekeeping -----------------------------------------------------------------------------------------

    /// Expires indicators, flags SLA breaches (callback per breached incident) and purges old events that do not
    /// belong to an open alert.
    HousekeepingResult housekeeping(TenantId tenant, long retentionDays, void delegate(Incident) @safe onBreach = null) {
        HousekeepingResult r;
        immutable nowUnix = clock.nowUnix();
        foreach (ind; src.indicators.findAll(tenant)) {
            if (ind.status != IndicatorStatus.active || !ind.validUntil.length) continue;
            immutable until = isoToUnix(ind.validUntil);
            if (until == long.min || until > nowUnix) continue;
            ind.status = IndicatorStatus.expired;
            stamp(ind);
            src.indicators.save(ind);
            r.expiredIndicators++;
        }
        foreach (inc; src.incidents.findAll(tenant)) {
            if (!DetectionEngine.isActive(inc.status) || inc.slaBreached || !inc.slaDueAt.length) continue;
            immutable due = isoToUnix(inc.slaDueAt);
            if (due == long.min || due > nowUnix) continue;
            inc.slaBreached = true;
            stamp(inc);
            src.incidents.save(inc);
            r.breachedIncidents++;
            if (onBreach !is null) onBreach(inc);
        }
        if (retentionDays > 0) {
            immutable limit = nowUnix - retentionDays * 86_400;
            bool[string] openAlerts;
            foreach (a; src.alerts.findAll(tenant))
                if (DetectionEngine.isOpen(a.status) || a.status == AlertStatus.escalated) openAlerts[a.id] = true;
            foreach (e; src.events.findAll(tenant)) {
                immutable t = isoToUnix(e.timestamp);
                if (t == long.min || t >= limit || (e.alertId in openAlerts) !is null) continue;
                if (src.events.remove(tenant, e.id)) r.purgedEvents++;
            }
        }
        return r;
    }

    // --- Helpers ----------------------------------------------------------------------------------------------

    /// Raises a new alert or extends the open alert of the same rule / indicator and group.
    private Alert raise(const ref SecurityEvent e, Severity severity, string title, string ruleId, string indicatorId,
        string groupKey, string tactic, string technique, string description, size_t eventsInWindow, out bool created) {
        immutable tenant = e.tenantId;
        immutable eventTime = isoToUnix(e.timestamp);
        foreach (a; src.alerts.findAll(tenant)) {
            if (a.correlationRuleId != ruleId || a.indicatorId != indicatorId || a.groupKey != groupKey) continue;
            if (!(DetectionEngine.isOpen(a.status) || a.status == AlertStatus.escalated)) continue;
            immutable last = isoToUnix(a.lastSeenAt);
            if (last != long.min && eventTime != long.min && eventTime - last > policy.alertDedupMinutes * 60) continue;
            a.eventCount++;
            if (e.timestamp > a.lastSeenAt) a.lastSeenAt = e.timestamp;
            if (severity > a.severity) a.severity = severity;
            if (!a.assetId.length && e.assetId.length) a.assetId = e.assetId;
            a.riskScore = risk(a);
            stamp(a);
            src.alerts.save(a);
            created = false;
            return a;
        }
        auto p = Json.emptyObject;
        p["title"] = title;
        p["severity"] = severity.to!string;
        if (ruleId.length) p["correlationRuleId"] = ruleId;
        if (indicatorId.length) p["indicatorId"] = indicatorId;
        if (e.assetId.length) p["assetId"] = e.assetId;
        p["groupKey"] = groupKey;
        p["sourceIp"] = e.sourceIp;
        p["destinationIp"] = e.destinationIp;
        p["username"] = e.username;
        p["hostname"] = e.hostname;
        p["mitreTactic"] = tactic;
        p["mitreTechnique"] = technique;
        p["firstSeenAt"] = e.timestamp;
        p["lastSeenAt"] = e.timestamp;
        p["description"] = description;
        auto system = systemPrincipal(tenant);
        auto alert = alertUseCase.create(system, p);
        alert.eventCount = max(1, cast(long) eventsInWindow);
        src.alerts.save(alert);
        created = true;
        return alert;
    }

    /// Recomputes the alert count, affected assets and severity (and SLA) of an incident.
    private void refreshIncident(TenantId tenant, IncidentId id) {
        Incident inc;
        if (!src.incidents.tryFind(tenant, id, inc)) return;
        string[] tags = inc.affectedAssets.split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
        long count;
        auto severity = inc.severity;
        foreach (a; src.alerts.findAll(tenant)) {
            if (a.incidentId != id) continue;
            count++;
            severity = max(severity, a.severity);
            Asset asset;
            if (a.assetId.length && src.assets.tryFind(tenant, a.assetId, asset) && !tags.canFind(asset.assetTag))
                tags ~= asset.assetTag;
        }
        inc.alertCount = count;
        inc.affectedAssets = tags.join(", ");
        if (severity > inc.severity) {
            inc.severity = severity;
            inc.slaDueAt = slaDue(inc);
        }
        stamp(inc);
        src.incidents.save(inc);
    }

    private string assetOf(const ref SecurityEvent e) {
        string byHost;
        foreach (a; src.assets.findAll(e.tenantId)) {
            if (a.status == AssetStatus.decommissioned) continue;
            if (a.ipAddress.length && (a.ipAddress == e.sourceIp || a.ipAddress == e.destinationIp))
                return a.id;
            if (!byHost.length && a.hostname.length && e.hostname.length && a.hostname.toLower == e.hostname.toLower)
                byHost = a.id;
        }
        return byHost;
    }

    private long risk(const ref Alert a) {
        Asset asset;
        immutable hasAsset = a.assetId.length && src.assets.tryFind(a.tenantId, a.assetId, asset);
        return DetectionEngine.riskScore(a.severity, hasAsset, asset.criticality);
    }

    private string slaDue(const ref Incident i) {
        auto t = isoToUnix(i.detectedAt);
        if (t == long.min) t = clock.nowUnix();
        return clock.iso(t + DetectionEngine.slaHours(i.severity) * 3600);
    }

    private SecurityEvent[] recentEvents(TenantId tenant, string untilIso) {
        auto until = isoToUnix(untilIso);
        if (until == long.min) until = clock.nowUnix();
        immutable from = until - policy.lookbackMinutes * 60;
        return src.events.findAll(tenant).filter!((ref e) {
            immutable t = isoToUnix(e.timestamp);
            return t != long.min && t >= from && t <= until;
        }).array;
    }

    private void requireUser(TenantId tenant, string username, string field) {
        if (username.length && userExists !is null && !userExists(tenant, username))
            throw new ValidationException([FieldError(field, "validation.unknownUser", [username])]);
    }

    private void stamp(T)(ref T item) {
        item.modifiedBy = systemActor;
        item.modifiedAt = clock.nowIso();
    }

    private auto repo(T)() {
        static if (is(T == Asset)) return src.assets;
        else static if (is(T == ThreatIndicator)) return src.indicators;
        else static if (is(T == CorrelationRule)) return src.rules;
        else static if (is(T == SecurityEvent)) return src.events;
        else static if (is(T == Alert)) return src.alerts;
        else static if (is(T == Incident)) return src.incidents;
        else static assert(0, "no repository for " ~ T.stringof);
    }

    private static string text(Json j, string key) @trusted {
        if (j.type != Json.Type.object) return "";
        auto p = key in j;
        return p !is null && p.type == Json.Type.string ? p.get!string.strip : "";
    }
}
