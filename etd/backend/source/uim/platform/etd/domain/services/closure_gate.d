/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.services.closure_gate;

import uim.platform.etd.domain.entities;
import uim.platform.etd.domain.enumerations;

@safe:

/// Facts that decide whether an incident may be closed.
struct IncidentAssessment {
    long linkedAlerts;
    long openAlerts;          /// linked alerts that are still open or under investigation
    bool rootCauseDocumented;
    bool contained;           /// incident went through containment (containedAt is set)
    bool ready;
    string[] blockers;        /// i18n keys of the unmet criteria (gate.*)
}

/// Incident closure gate (pure domain service).
/// An incident may be closed when its root cause is documented, it was contained and no linked alert
/// is still open. A false-positive verdict only requires that no linked alert is still open.
struct ClosureGate {
    IncidentAssessment evaluate(const ref Incident incident, const(Alert)[] alerts) const pure {
        IncidentAssessment r;
        foreach (ref a; alerts) {
            if (a.incidentId != incident.id) continue;
            r.linkedAlerts++;
            if (isOpen(a)) r.openAlerts++;
        }
        r.rootCauseDocumented = incident.rootCause.length > 0;
        r.contained = incident.containedAt.length > 0;
        if (!r.rootCauseDocumented) r.blockers ~= "gate.rootCause";
        if (!r.contained) r.blockers ~= "gate.notContained";
        if (r.openAlerts > 0) r.blockers ~= "gate.openAlerts";
        r.ready = r.blockers.length == 0;
        return r;
    }

    static bool isOpen(const ref Alert a) pure nothrow {
        return a.status == AlertStatus.open || a.status == AlertStatus.investigating;
    }
}

unittest {
    ClosureGate gate;
    Incident inc;
    inc.id = "INC-1";
    Alert a1, a2, other;
    a1.incidentId = "INC-1";
    a2.incidentId = "INC-1";
    a2.status = AlertStatus.escalated;
    other.incidentId = "INC-2";

    auto r = gate.evaluate(inc, [a1, a2, other]);
    assert(!r.ready && r.linkedAlerts == 2 && r.openAlerts == 1);
    assert(r.blockers == ["gate.rootCause", "gate.notContained", "gate.openAlerts"]);

    inc.rootCause = "Weak password";
    inc.containedAt = "2026-12-03T10:00:00Z";
    a1.status = AlertStatus.closed;
    assert(gate.evaluate(inc, [a1, a2, other]).ready);
}
