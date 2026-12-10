/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.incident;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Security incident, handled along the NIST incident response phases. Alerts are escalated into it; closing
/// it (SOC manager) resolves its alerts. The response SLA follows from the severity.
struct Incident {
    enum entitySet = "incidents";
    enum collection = "siem_incidents";
    enum icon = "sap-icon://shield";
    enum editScope = Scope.Respond;                        /// worked on by incident responders

    mixin EntityKey;
    @Column string incidentNumber;                        /// defaults to the key
    @Required @Column string title;
    @Column Severity severity = Severity.medium;
    @Column IncidentCategory category = IncidentCategory.other;
    @Column string leadAnalyst;                           /// username; defaults to the creator
    string attackVector;
    string mitreTactics;
    string affectedAssets;                                /// asset tags (system, from the escalated alerts)
    @System long alertCount;                              /// escalated alerts (system)
    @DateTimeValue string detectedAt;                     /// defaults to now
    @System @Column @DateTimeValue string slaDueAt;       /// detectedAt + response time of the severity (system)
    @System bool slaBreached;                             /// SLA passed while the incident was active (system)
    @System @DateTimeValue string containedAt;
    @System @DateTimeValue string closedAt;
    @System UserId closedBy;
    @LongText string summary;
    @LongText string containmentActions;
    @LongText string rootCause;
    @LongText string lessonsLearned;                      /// required to close high / critical incidents
    @Column IncidentStatus status = IncidentStatus.open;
    mixin AuditTrail;
}
