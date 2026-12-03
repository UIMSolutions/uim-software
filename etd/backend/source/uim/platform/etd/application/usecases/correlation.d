/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.application.usecases.correlation;

import std.conv : to;
import vibe.data.json : Json;
import uim.platform.etd.application.services;
import uim.platform.etd.application.usecases.manage_entities;
import uim.platform.etd.domain;
import uim.platform.etd.ports;

@safe:

/// Outcome of correlating one security event.
struct CorrelationResult {
    string[] alertIds;       /// alerts raised or updated
    string matchedRuleId;
    string matchedIndicatorId;
}

/// Real-time correlation of incoming security events with the active detection rules (threshold within
/// a time window) and the active threat indicators. A match raises an alert, or adds the event to the
/// open alert of the same rule / indicator and log source (de-duplication).
class CorrelationUseCase {
    private IRepository!SecurityEvent events;
    private IRepository!DetectionRule rules;
    private IRepository!ThreatIndicator indicators;
    private IRepository!Alert alerts;
    private IRepository!LogSource sources;
    private ManageEntitiesUseCase!Alert alertCommands;
    private IClock clock;

    this(IRepository!SecurityEvent events, IRepository!DetectionRule rules, IRepository!ThreatIndicator indicators,
        IRepository!Alert alerts, IRepository!LogSource sources, ManageEntitiesUseCase!Alert alertCommands, IClock clock) {
        this.events = events;
        this.rules = rules;
        this.indicators = indicators;
        this.alerts = alerts;
        this.sources = sources;
        this.alertCommands = alertCommands;
        this.clock = clock;
    }

    /// Correlates a stored event (called for every "security-events.created" domain event).
    CorrelationResult correlate(TenantId tenant, string eventId) {
        CorrelationResult result;
        SecurityEvent event;
        if (!events.tryFind(tenant, eventId, event) || event.status != EventStatus.received)
            return result;

        auto engine = systemPrincipal(tenant);
        touchSource(event);

        // 1. Detection rules (threshold within window, per log source)
        foreach (rule; Correlation.candidateRules(event, rules.findAll(tenant))) {
            immutable since = clock.iso(clock.nowUnix() - rule.windowMinutes * 60);
            long hits;
            foreach (e; events.findAll(tenant))
                if (e.logSourceId == event.logSourceId && Correlation.matchesType(rule.eventType, e.eventType)
                        && e.occurredAt >= since && e.status != EventStatus.ignored)
                    hits++;
            if (hits < rule.threshold)
                continue;

            auto severity = Correlation.alertSeverity(rule.severity, event.severity);
            auto alertId = raiseOrAppend(engine, event, "ruleId", rule.id, severity,
                rule.name ~ (event.actorUser.length ? " - " ~ event.actorUser : ""),
                "Rule " ~ rule.id ~ " (" ~ rule.mitreTactic ~ " " ~ rule.mitreTechnique ~ "): " ~ hits.to!string
                    ~ " x " ~ event.eventType ~ " within " ~ rule.windowMinutes.to!string ~ " min");
            result.alertIds ~= alertId;
            if (!result.matchedRuleId.length) result.matchedRuleId = rule.id;

            DetectionRule updated = cast(DetectionRule) rule;
            updated.triggerCount++;
            updated.lastTriggeredAt = clock.nowIso();
            rules.save(updated);
        }

        // 2. Threat indicators (IOC match)
        ThreatIndicator ioc;
        if (Correlation.matchIndicator(event, indicators.findAll(tenant), clock.nowIso()[0 .. 10], ioc)) {
            auto severity = Correlation.alertSeverity(ioc.severity, event.severity);
            auto alertId = raiseOrAppend(engine, event, "indicatorId", ioc.id, severity,
                "IOC match " ~ ioc.indicatorType.to!string ~ " " ~ ioc.value,
                "Event " ~ event.id ~ " (" ~ event.eventType ~ ") matched indicator " ~ ioc.id ~ " from " ~ ioc.source);
            result.alertIds ~= alertId;
            result.matchedIndicatorId = ioc.id;
            ioc.hitCount++;
            ioc.lastSeenAt = clock.nowIso();
            indicators.save(ioc);
        }

        if (result.alertIds.length) {
            event.status = EventStatus.correlated;
            event.matchedRuleId = result.matchedRuleId;
            event.matchedIndicatorId = result.matchedIndicatorId;
            event.alertId = result.alertIds[0];
            event.modifiedBy = engine.username;
            event.modifiedAt = clock.nowIso();
            events.save(event);
        }
        return result;
    }

    private string raiseOrAppend(const ref Principal engine, const ref SecurityEvent event, string key, string keyValue,
        Severity severity, string summary, string details) {
        foreach (a; alerts.findAll(event.tenantId)) {
            immutable sameKey = key == "ruleId" ? a.ruleId == keyValue : a.indicatorId == keyValue;
            if (sameKey && a.logSourceId == event.logSourceId && ClosureGate.isOpen(a)) {
                a.eventCount++;
                if (severity > a.severity) a.severity = severity;
                a.modifiedBy = engine.username;
                a.modifiedAt = clock.nowIso();
                alerts.save(a);
                return a.id;
            }
        }
        auto j = Json.emptyObject;
        j["summary"] = summary;
        j[key] = keyValue;
        if (event.logSourceId.length) j["logSourceId"] = event.logSourceId;
        j["severity"] = severity.to!string;
        j["details"] = details;
        return alertCommands.create(engine, j).id;
    }

    private void touchSource(const ref SecurityEvent event) {
        LogSource source;
        if (!event.logSourceId.length || !sources.tryFind(event.tenantId, event.logSourceId, source))
            return;
        source.lastEventAt = event.occurredAt;
        if (source.status == LogSourceStatus.silent || source.status == LogSourceStatus.onboarding)
            source.status = LogSourceStatus.active;
        sources.save(source);
    }

    /// Technical identity of the correlation engine.
    static Principal systemPrincipal(TenantId tenant) {
        Principal p;
        p.userId = "system";
        p.username = "correlation-engine";
        p.displayName = "Correlation Engine";
        p.tenantId = tenant;
        p.scopes = [Scope.Display, Scope.Edit];
        return p;
    }
}
