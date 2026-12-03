/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.application.usecases.incident_response;

import std.conv : to;
import vibe.data.json : Json;
import uim.platform.etd.application.services;
import uim.platform.etd.application.usecases.manage_entities;
import uim.platform.etd.domain;
import uim.platform.etd.ports;

@safe:

/// Incident response process: closure gate, escalation of alerts into incidents and threat
/// intelligence synchronization of indicators (cross-aggregate rules and commands).
class IncidentResponseUseCase {
    private ManageEntitiesUseCase!Incident incidents;
    private ManageEntitiesUseCase!Alert alertCommands;
    private IRepository!Incident incidentRepo;
    private IRepository!Alert alerts;
    private IRepository!ThreatIndicator indicators;
    private IThreatIntelGateway threatIntel;
    private IClock clock;
    private ClosureGate gate;

    this(ManageEntitiesUseCase!Incident incidents, ManageEntitiesUseCase!Alert alertCommands,
        IRepository!Incident incidentRepo, IRepository!Alert alerts, IRepository!ThreatIndicator indicators,
        IThreatIntelGateway threatIntel, IClock clock) {
        this.incidents = incidents;
        this.alertCommands = alertCommands;
        this.incidentRepo = incidentRepo;
        this.alerts = alerts;
        this.indicators = indicators;
        this.threatIntel = threatIntel;
        this.clock = clock;
    }

    /// Closure assessment of an incident (GET /api/v1/etd/incidents/:id/assessment).
    IncidentAssessment assessment(const ref Principal actor, string incidentId) {
        requireScope(actor, Scope.Display);
        Incident incident;
        if (!incidentRepo.tryFind(actor.tenantId, incidentId, incident))
            throw new NotFoundException(Incident.entitySet, incidentId);
        return evaluate(incident);
    }

    IncidentAssessment evaluate(const ref Incident incident) {
        return gate.evaluate(incident, alerts.findAll(incident.tenantId));
    }

    /// Rule for incidents: closing requires a passed closure gate; a false-positive verdict requires
    /// that no linked alert is still open.
    void incidentRule(const ref Principal actor, const ref Incident before, const ref Incident after) {
        if (after.status == before.status)
            return;
        if (after.status == IncidentStatus.closed) {
            auto r = evaluate(after);
            if (r.ready) return;
            FieldError[] details;
            foreach (b; r.blockers)
                details ~= FieldError(b == "gate.rootCause" ? "rootCause" : "status", b, [r.openAlerts.to!string]);
            throw new EtdException(ErrorKind.conflict, "error.closureGate", [after.title], details);
        }
        if (after.status == IncidentStatus.falsePositive) {
            auto r = evaluate(after);
            if (r.openAlerts > 0)
                throw new EtdException(ErrorKind.conflict, "error.closureGate", [after.title],
                    [FieldError("status", "gate.openAlerts", [r.openAlerts.to!string])]);
        }
    }

    /// Rule for alerts: an escalated alert must reference its incident.
    void alertRule(const ref Principal actor, const ref Alert before, const ref Alert after) {
        if (after.status == AlertStatus.escalated && !after.incidentId.length)
            throw new ValidationException([FieldError("incidentId", "validation.required")]);
    }

    /// Escalates an alert into a new incident (POST /api/v1/etd/alerts/:id/escalate).
    /// Optional payload fields override the incident defaults (title, category, severity, assignedTo).
    Incident escalate(const ref Principal actor, string alertId, Json payload) {
        requireScope(actor, Scope.Edit);
        auto alert = alertCommands.get(actor, alertId);
        if (!ClosureGate.isOpen(alert))
            throw new ConflictException("error.alertNotOpen", [alert.id, alert.status.to!string]);

        auto j = Json.emptyObject;
        j["title"] = alert.summary;
        j["severity"] = alert.severity.to!string;
        j["description"] = alert.details;
        j["assignedTo"] = alert.assignedTo.length ? alert.assignedTo : actor.username;
        if (alert.logSourceId.length) j["affectedSourceId"] = alert.logSourceId;
        j["status"] = IncidentStatus.triaged.to!string;
        if (payload.type == Json.Type.object)
            foreach (key; ["title", "category", "severity", "assignedTo", "description"])
                if (auto v = key in payload) j[key] = *v;

        auto incident = incidents.create(actor, j);
        auto link = Json.emptyObject;
        link["status"] = AlertStatus.escalated.to!string;
        link["incidentId"] = incident.id;
        alertCommands.update(actor, alert.id, link);
        return incident;
    }

    /// Synchronizes an indicator with the threat intelligence platform (POST /api/v1/etd/threat-indicators/:id/sync).
    ThreatIndicator syncIndicator(const ref Principal actor, string indicatorId) {
        requireScope(actor, Scope.Edit);
        ThreatIndicator ioc;
        if (!indicators.tryFind(actor.tenantId, indicatorId, ioc))
            throw new NotFoundException(ThreatIndicator.entitySet, indicatorId);
        if (ioc.status != IndicatorStatus.active)
            throw new ConflictException("error.indicatorNotActive", [ioc.value, ioc.status.to!string]);
        auto r = threatIntel.sync(ioc);
        if (!r.success)
            throw new EtdException(ErrorKind.unavailable, "error.threatIntel", [r.message]);
        ioc.externalRef = r.externalRef;
        if (r.confidence >= 0 && r.confidence <= 100) ioc.confidence = r.confidence;
        ioc.modifiedBy = actor.username;
        ioc.modifiedAt = clock.nowIso();
        indicators.save(ioc);
        return ioc;
    }
}

/// JSON view of a closure assessment.
Json assessmentView(const IncidentAssessment r) {
    auto j = Json.emptyObject;
    j["linkedAlerts"] = r.linkedAlerts;
    j["openAlerts"] = r.openAlerts;
    j["rootCauseDocumented"] = r.rootCauseDocumented;
    j["contained"] = r.contained;
    j["ready"] = r.ready;
    auto blockers = Json.emptyArray;
    foreach (b; r.blockers) blockers ~= Json(b);
    j["blockers"] = blockers;
    return j;
}
