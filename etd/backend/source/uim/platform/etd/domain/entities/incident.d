/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.entities.incident;

import uim.platform.etd.domain.entities.base;
import uim.platform.etd.domain.enumerations;
import uim.platform.etd.domain.types;

@safe:

/// Security incident (NIST SP 800-61 lifecycle: triage → investigation → containment → eradication →
/// recovery → closure). Closing requires the closure gate (root cause, no open alerts) and, for high
/// and critical incidents, the Approve scope.
struct Incident {
    enum entitySet = "incidents";
    enum collection = "etd_incidents";
    enum icon = "sap-icon://shield";

    mixin EntityKey;
    @Required @Column string title;
    @Column IncidentCategory category = IncidentCategory.other;
    @Column Severity severity = Severity.medium;
    @Column IncidentStatus status = IncidentStatus.open;
    @Column string assignedTo;
    @Ref("log-sources") string affectedSourceId;
    @DateTimeValue string detectedAt;
    @DateTimeValue string containedAt;
    @DateTimeValue string closedAt;
    UserId closedBy;
    @LongText string description;
    @LongText string rootCause;
    @LongText string lessonsLearned;
    mixin AuditTrail;
}
